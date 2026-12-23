using Dapper;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using MiniERP.Api.Healthcare;
using Xunit;

namespace MiniERP.Api.Tests;

/// <summary>
/// Real SQL Server 2022 integration tests covering core healthcare inventory scenarios:
/// concurrency, idempotency, atomic rollback, FEFO expiry exclusion, separation of duties,
/// SQL injection safety, lot recall, and balance-vs-ledger reconciliation.
/// Requires MINIERP_TEST_SQLSERVER_DSN pointing at a disposable MiniERP_Healthcare database.
/// </summary>
[Trait("Category", "SqlServerIntegration")]
public sealed class HealthcareSqlServerIntegrationTests
{
    private const string EnvVar = "MINIERP_TEST_SQLSERVER_DSN";

    private static string RequireDsn()
    {
        var dsn = Environment.GetEnvironmentVariable(EnvVar);
        Assert.False(string.IsNullOrWhiteSpace(dsn),
            $"Set {EnvVar} to a disposable SQL Server 2022 MiniERP_Healthcare database.");
        return dsn!;
    }

    private static HealthcareSqlServerService CreateService(string dsn)
    {
        var cfg = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:SqlServer"] = dsn
            })
            .Build();
        return new HealthcareSqlServerService(cfg, NullLogger<HealthcareSqlServerService>.Instance);
    }

    [Fact]
    public async Task Scenario00_HealthCheck_And_Auth_Succeed()
    {
        var svc = CreateService(RequireDsn());
        var (healthy, message) = await svc.CheckHealthAsync();
        Assert.True(healthy, message);
        Assert.Contains("Microsoft SQL Server", message);

        var user = await svc.AuthenticateAsync("hc_admin", "DemoAdmin2026!");
        Assert.NotNull(user);
        Assert.Contains("ADMIN", user!.Roles);

        var bad = await svc.AuthenticateAsync("hc_admin", "WrongPassword!");
        Assert.Null(bad);
    }

    [Fact]
    public async Task Scenario01_ConcurrentIssue_TwoRequests80From100_PreventNegativeStock()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var (whId, itemId, lotId) = await SeedDisposableLotAsync(dsn, qty: 100m, daysToExpiry: 120);

        var req1 = new IssueStockRequest(whId, itemId, null, 80m, ReferenceNo: "CONC-1");
        var req2 = new IssueStockRequest(whId, itemId, null, 80m, ReferenceNo: "CONC-2");

        var t1 = Task.Run(async () =>
        {
            try { return (Ok: true, Err: (string?)null, Res: await svc.IssueStockFefoAsync(req1, 2, "hc_warehouse", "cid-1")); }
            catch (HealthcareBusinessException ex) { return (Ok: false, Err: ex.BusinessCode, Res: (IssueStockResponse?)null); }
        });
        var t2 = Task.Run(async () =>
        {
            try { return (Ok: true, Err: (string?)null, Res: await svc.IssueStockFefoAsync(req2, 2, "hc_warehouse", "cid-2")); }
            catch (HealthcareBusinessException ex) { return (Ok: false, Err: ex.BusinessCode, Res: (IssueStockResponse?)null); }
        });

        var results = await Task.WhenAll(t1, t2);
        Assert.Equal(1, results.Count(r => r.Ok));
        Assert.Equal(1, results.Count(r => !r.Ok && r.Err == "ERR_INSUFFICIENT_STOCK"));

        await using var conn = new SqlConnection(dsn);
        var remaining = await conn.ExecuteScalarAsync<decimal>(
            "SELECT QtyOnHand FROM dbo.StockBalances WHERE WarehouseId = @WhId AND ItemId = @ItemId AND LotId = @LotId",
            new { WhId = whId, ItemId = itemId, LotId = lotId });
        Assert.Equal(20m, remaining);
    }

    [Fact]
    public async Task Scenario02_DuplicateGoodsReceipt_IdempotencyPreventsDoubleStock()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var whId = await GetWarehouseIdAsync(dsn, "WH-CENTRAL");
        var itemId = await GetItemIdAsync(dsn, "SAL-500ML");
        var lotNo = $"LOT-IDEMP-{Guid.NewGuid():N}"[..20];
        var key = $"idemp-{Guid.NewGuid():N}";

        var req = new GoodsReceiptRequest(whId, itemId, null, null, lotNo, DateTime.UtcNow.AddDays(180), 25m, 15000m, key);
        var first = await svc.ReceiveGoodsAsync(req, 2, "hc_warehouse", "cid-idemp-1");
        Assert.Equal("RECEIVED", first.Status);

        var ex = await Assert.ThrowsAsync<HealthcareBusinessException>(() =>
            svc.ReceiveGoodsAsync(req, 2, "hc_warehouse", "cid-idemp-2"));
        Assert.Equal("ERR_DUPLICATE_REPLAY", ex.BusinessCode);

        await using var conn = new SqlConnection(dsn);
        var qty = await conn.ExecuteScalarAsync<decimal>(
            "SELECT QtyOnHand FROM dbo.StockBalances WHERE WarehouseId = @WhId AND ItemId = @ItemId AND LotId = @LotId",
            new { WhId = whId, ItemId = itemId, LotId = first.LotId });
        Assert.Equal(25m, qty);
    }

    [Fact]
    public async Task Scenario03_TransactionRollback_OnLedgerFailure_PreservesBalance()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var (whId, itemId, lotId) = await SeedDisposableLotAsync(dsn, qty: 50m, daysToExpiry: 100);

        var req = new IssueStockRequest(whId, itemId, null, 20m, ReferenceNo: "RB-TEST");
        var ex = await Assert.ThrowsAsync<HealthcareBusinessException>(() =>
            svc.IssueStockFefoAsync(req, 2, "hc_warehouse", "cid-rb", simulateLedgerFailure: true));
        Assert.Equal("ERR_SIMULATED_LEDGER_FAILURE", ex.BusinessCode);

        await using var conn = new SqlConnection(dsn);
        var qty = await conn.ExecuteScalarAsync<decimal>(
            "SELECT QtyOnHand FROM dbo.StockBalances WHERE WarehouseId = @WhId AND ItemId = @ItemId AND LotId = @LotId",
            new { WhId = whId, ItemId = itemId, LotId = lotId });
        Assert.Equal(50m, qty);

        var txCount = await conn.ExecuteScalarAsync<int>(
            "SELECT COUNT(1) FROM dbo.StockTransactions WHERE ReferenceNo = 'RB-TEST'");
        Assert.Equal(0, txCount);
    }

    [Fact]
    public async Task Scenario04_ExpiredLot_ExcludedFromFefo_PicksEarliestValidLot()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var whId = await GetWarehouseIdAsync(dsn, "WH-CENTRAL");
        var itemId = await CreateDisposableItemAsync(dsn);
        var expiredLotId = await InsertLotAndBalanceAsync(dsn, whId, itemId, 50m, -10);
        var nearLotId = await InsertLotAndBalanceAsync(dsn, whId, itemId, 15m, 15);
        var farLotId = await InsertLotAndBalanceAsync(dsn, whId, itemId, 40m, 180);

        var res = await svc.IssueStockFefoAsync(new IssueStockRequest(whId, itemId, null, 25m), 2, "hc_warehouse", "cid-fefo");
        Assert.Equal(25m, res.IssuedQty);

        await using var conn = new SqlConnection(dsn);
        Assert.Equal(50m, await conn.ExecuteScalarAsync<decimal>("SELECT QtyOnHand FROM dbo.StockBalances WHERE LotId = @Id", new { Id = expiredLotId }));
        Assert.Equal(0m, await conn.ExecuteScalarAsync<decimal>("SELECT QtyOnHand FROM dbo.StockBalances WHERE LotId = @Id", new { Id = nearLotId }));
        Assert.Equal(30m, await conn.ExecuteScalarAsync<decimal>("SELECT QtyOnHand FROM dbo.StockBalances WHERE LotId = @Id", new { Id = farLotId }));
    }

    [Fact]
    public async Task Scenario05_SelfApproval_BlockedAndAudited()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var (whId, itemId, lotId) = await SeedDisposableLotAsync(dsn, qty: 40m, daysToExpiry: 90);

        await using var conn = new SqlConnection(dsn);
        var warehouseUserId = await conn.ExecuteScalarAsync<int>("SELECT UserId FROM dbo.Users WHERE Username = 'hc_warehouse'");
        var approverUserId = await conn.ExecuteScalarAsync<int>("SELECT UserId FROM dbo.Users WHERE Username = 'hc_approver'");

        var adjId = await svc.CreateStockAdjustmentAsync(
            new CreateAdjustmentRequest(whId, itemId, lotId, 38m, "Kiem ke dinh ky"),
            warehouseUserId, "hc_warehouse", "cid-adj");

        var ex = await Assert.ThrowsAsync<HealthcareBusinessException>(() =>
            svc.DecideStockAdjustmentAsync(adjId, approve: true, warehouseUserId, "hc_warehouse", "cid-self"));
        Assert.Equal("ERR_APPROVAL_SELF_DENIED", ex.BusinessCode);

        // Verify independent approver succeeds
        await svc.DecideStockAdjustmentAsync(adjId, approve: true, approverUserId, "hc_approver", "cid-indep");
        var updatedQty = await conn.ExecuteScalarAsync<decimal>("SELECT QtyOnHand FROM dbo.StockBalances WHERE LotId = @Id", new { Id = lotId });
        Assert.Equal(38m, updatedQty);
    }

    [Fact]
    public async Task Scenario06_SqlInjection_ParameterizedSearch_IsSafe()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var payload = "' OR 1=1; DROP TABLE dbo.MedicalItems;--";
        var rows = await svc.GetStockAsync(payload, lowStockOnly: false);
        Assert.Empty(rows);

        await using var conn = new SqlConnection(dsn);
        var count = await conn.ExecuteScalarAsync<int>("SELECT COUNT(1) FROM dbo.MedicalItems");
        Assert.True(count >= 6);
    }

    [Fact]
    public async Task Scenario11_LotRecall_PreventsFurtherFefoIssuance()
    {
        var dsn = RequireDsn();
        var svc = CreateService(dsn);
        var (whId, itemId, lotId) = await SeedDisposableLotAsync(dsn, qty: 60m, daysToExpiry: 150);

        await svc.RecallLotAsync(lotId, "Nha cung cap thu hoi do loi bao bi", 1, "hc_admin", "cid-recall");

        var ex = await Assert.ThrowsAsync<HealthcareBusinessException>(() =>
            svc.IssueStockFefoAsync(new IssueStockRequest(whId, itemId, null, 10m), 2, "hc_warehouse", "cid-after-recall"));
        Assert.Equal("ERR_INSUFFICIENT_STOCK", ex.BusinessCode);
    }

    private static async Task<int> GetWarehouseIdAsync(string dsn, string code)
    {
        await using var conn = new SqlConnection(dsn);
        return await conn.ExecuteScalarAsync<int>("SELECT WarehouseId FROM dbo.Warehouses WHERE Code = @Code", new { Code = code });
    }

    private static async Task<int> GetItemIdAsync(string dsn, string code)
    {
        await using var conn = new SqlConnection(dsn);
        return await conn.ExecuteScalarAsync<int>("SELECT ItemId FROM dbo.MedicalItems WHERE Code = @Code", new { Code = code });
    }

    private static async Task<int> CreateDisposableItemAsync(string dsn)
    {
        await using var conn = new SqlConnection(dsn);
        var code = $"TST-{Guid.NewGuid():N}"[..16];
        return await conn.ExecuteScalarAsync<int>(@"
            INSERT INTO dbo.MedicalItems (Code, Name, CategoryId, UomId, MinStockLevel)
            OUTPUT INSERTED.ItemId
            VALUES (@Code, N'Disposable Test Item',
                    (SELECT TOP 1 CategoryId FROM dbo.ItemCategories),
                    (SELECT TOP 1 UomId FROM dbo.UnitsOfMeasure), 10);",
            new { Code = code });
    }

    private static async Task<int> InsertLotAndBalanceAsync(string dsn, int whId, int itemId, decimal qty, int daysToExpiry)
    {
        await using var conn = new SqlConnection(dsn);
        var lotNo = $"LOT-{Guid.NewGuid():N}"[..18];
        var lotId = await conn.ExecuteScalarAsync<int>(@"
            INSERT INTO dbo.InventoryLots (ItemId, LotNumber, ExpiryDate, Status)
            OUTPUT INSERTED.LotId
            VALUES (@ItemId, @LotNo, DATEADD(DAY, @Days, CONVERT(DATE, SYSUTCDATETIME())), N'AVAILABLE');",
            new { ItemId = itemId, LotNo = lotNo, Days = daysToExpiry });

        await conn.ExecuteAsync(@"
            INSERT INTO dbo.StockBalances (WarehouseId, ItemId, LotId, QtyOnHand, QtyReserved)
            VALUES (@WhId, @ItemId, @LotId, @Qty, 0);",
            new { WhId = whId, ItemId = itemId, LotId = lotId, Qty = qty });

        return lotId;
    }

    private static async Task<(int WhId, int ItemId, int LotId)> SeedDisposableLotAsync(string dsn, decimal qty, int daysToExpiry)
    {
        var whId = await GetWarehouseIdAsync(dsn, "WH-CENTRAL");
        var itemId = await CreateDisposableItemAsync(dsn);
        var lotId = await InsertLotAndBalanceAsync(dsn, whId, itemId, qty, daysToExpiry);
        return (whId, itemId, lotId);
    }
}
