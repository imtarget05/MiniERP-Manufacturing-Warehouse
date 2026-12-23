using System.Data;
using Dapper;
using Microsoft.Data.SqlClient;
using MiniERP.Api.Services;

namespace MiniERP.Api.Healthcare;

/// <summary>
/// SQL Server 2022 data access service for the Healthcare Inventory simulation module.
/// Uses Microsoft.Data.SqlClient + Dapper with parameterized queries and T-SQL stored procedures.
/// </summary>
public sealed class HealthcareSqlServerService
{
    private readonly string? _connectionString;
    private readonly ILogger<HealthcareSqlServerService> _logger;

    public HealthcareSqlServerService(IConfiguration configuration, ILogger<HealthcareSqlServerService> logger)
    {
        _connectionString = configuration.GetConnectionString("SqlServer")
            ?? configuration["MINIERP_SQLSERVER_DSN"];
        _logger = logger;
    }

    public bool IsConfigured => !string.IsNullOrWhiteSpace(_connectionString);

    private SqlConnection CreateConnection()
    {
        if (string.IsNullOrWhiteSpace(_connectionString))
            throw new HealthcareBusinessException(0, "ERR_SQLSERVER_NOT_CONFIGURED",
                StatusCodes.Status503ServiceUnavailable,
                "SQL Server connection string 'ConnectionStrings:SqlServer' is not configured.");
        return new SqlConnection(_connectionString);
    }

    public async Task<(bool Healthy, string Message)> CheckHealthAsync(CancellationToken ct = default)
    {
        if (!IsConfigured) return (false, "Not configured");
        try
        {
            await using var conn = CreateConnection();
            await conn.OpenAsync(ct);
            var version = await conn.ExecuteScalarAsync<string>(
                new CommandDefinition("SELECT @@VERSION", cancellationToken: ct));
            return (true, string.IsNullOrWhiteSpace(version) ? "OK" : version.Split('\n')[0].Trim());
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "SQL Server health probe failed");
            return (false, "Database unavailable");
        }
    }

    public async Task<HealthcareUserDto?> AuthenticateAsync(string username, string password)
    {
        await using var conn = CreateConnection();
        const string sql = @"
            SELECT u.UserId, u.Username, u.PasswordHash, u.FullName, d.Code AS DepartmentCode
            FROM dbo.Users u
            LEFT JOIN dbo.Departments d ON d.DepartmentId = u.DepartmentId
            WHERE u.Username = @Username AND u.IsActive = 1;";

        var user = await conn.QuerySingleOrDefaultAsync<dynamic>(sql, new { Username = username.Trim() });
        if (user is null) return null;

        if (!PasswordHashService.Verify(password, (string)user.PasswordHash))
            return null;

        const string roleSql = @"
            SELECT r.Code
            FROM dbo.UserRoles ur
            INNER JOIN dbo.Roles r ON r.RoleId = ur.RoleId
            WHERE ur.UserId = @UserId;";

        var roles = (await conn.QueryAsync<string>(roleSql, new { UserId = (int)user.UserId })).ToArray();
        return new HealthcareUserDto((int)user.UserId, (string)user.Username, (string)user.FullName,
            (string?)user.DepartmentCode, roles);
    }

    public async Task<IReadOnlyList<MedicalItemDto>> GetStockAsync(string? search, bool lowStockOnly)
    {
        await using var conn = CreateConnection();
        const string sql = @"
            SELECT
                ItemId, ItemCode AS Code, ItemName AS Name, CategoryName, UomCode,
                CAST(1 AS BIT) AS IsConsumable, MinStockLevel,
                EligibleQty, TotalQtyOnHand, IsBelowMinStock
            FROM dbo.vw_CurrentStock
            WHERE (@Search IS NULL OR ItemCode LIKE @Pattern OR ItemName LIKE @Pattern)
              AND (@LowStockOnly = 0 OR IsBelowMinStock = 1)
            ORDER BY ItemCode;";

        var trimmed = string.IsNullOrWhiteSpace(search) ? null : search.Trim();
        var rows = await conn.QueryAsync<MedicalItemDto>(sql, new
        {
            Search = trimmed,
            Pattern = trimmed is null ? null : $"%{trimmed}%",
            LowStockOnly = lowStockOnly ? 1 : 0
        });
        return rows.ToList();
    }

    public async Task<IReadOnlyList<LotSummaryDto>> GetNearExpiryLotsAsync(int daysThreshold = 90)
    {
        await using var conn = CreateConnection();
        const string sql = @"
            SELECT
                LotId, LotNumber, ItemId, ItemCode, ItemName, WarehouseCode,
                ExpiryDate, DaysToExpiry, Status, QuarantineReason, QtyOnHand, ExpiryBand
            FROM dbo.vw_NearExpiryLots
            WHERE DaysToExpiry <= @DaysThreshold OR Status IN (N'QUARANTINE', N'RECALLED', N'EXPIRED')
            ORDER BY ExpiryDate ASC, LotId ASC;";
        var rows = await conn.QueryAsync<LotSummaryDto>(sql, new { DaysThreshold = daysThreshold });
        return rows.ToList();
    }

    public async Task<GoodsReceiptResponse> ReceiveGoodsAsync(
        GoodsReceiptRequest req, int actorUserId, string actorUsername, string? correlationId)
    {
        await using var conn = CreateConnection();
        var p = new DynamicParameters();
        p.Add("@WarehouseId", req.WarehouseId);
        p.Add("@ItemId", req.ItemId);
        p.Add("@SupplierId", req.SupplierId);
        p.Add("@PurchaseOrderId", req.PurchaseOrderId);
        p.Add("@LotNumber", req.LotNumber);
        p.Add("@ExpiryDate", req.ExpiryDate.Date, DbType.Date);
        p.Add("@Quantity", req.Quantity);
        p.Add("@UnitPrice", req.UnitPrice);
        p.Add("@IdempotencyKey", string.IsNullOrWhiteSpace(req.IdempotencyKey) ? null : req.IdempotencyKey.Trim());
        p.Add("@ActorUserId", actorUserId);
        p.Add("@ActorUsername", actorUsername);
        p.Add("@CorrelationId", correlationId);
        p.Add("@Notes", req.Notes);
        p.Add("@TransactionNo", dbType: DbType.String, size: 40, direction: ParameterDirection.Output);
        p.Add("@LotId", dbType: DbType.Int32, direction: ParameterDirection.Output);

        await ExecuteSpAsync(conn, "dbo.usp_ReceiveGoods", p);
        return new GoodsReceiptResponse(
            p.Get<string>("@TransactionNo"),
            p.Get<int>("@LotId"),
            "RECEIVED");
    }

    public async Task<IssueStockResponse> IssueStockFefoAsync(
        IssueStockRequest req, int actorUserId, string actorUsername, string? correlationId,
        bool simulateLedgerFailure = false)
    {
        await using var conn = CreateConnection();
        var p = new DynamicParameters();
        p.Add("@WarehouseId", req.WarehouseId);
        p.Add("@ItemId", req.ItemId);
        p.Add("@DepartmentId", req.DepartmentId);
        p.Add("@Quantity", req.Quantity);
        p.Add("@AllowPartial", req.AllowPartial);
        p.Add("@ReferenceNo", req.ReferenceNo);
        p.Add("@IdempotencyKey", string.IsNullOrWhiteSpace(req.IdempotencyKey) ? null : req.IdempotencyKey.Trim());
        p.Add("@ActorUserId", actorUserId);
        p.Add("@ActorUsername", actorUsername);
        p.Add("@CorrelationId", correlationId);
        p.Add("@Notes", req.Notes);
        p.Add("@SimulateLedgerFailure", simulateLedgerFailure);
        p.Add("@TransactionNo", dbType: DbType.String, size: 40, direction: ParameterDirection.Output);
        p.Add("@IssuedQty", dbType: DbType.Decimal, precision: 18, scale: 3, direction: ParameterDirection.Output);

        await ExecuteSpAsync(conn, "dbo.usp_IssueStockFefo", p);
        return new IssueStockResponse(
            p.Get<string>("@TransactionNo"),
            p.Get<decimal>("@IssuedQty"));
    }

    public async Task<string> TransferStockAsync(
        TransferStockRequest req, int actorUserId, string actorUsername, string? correlationId)
    {
        await using var conn = CreateConnection();
        var p = new DynamicParameters();
        p.Add("@SourceWarehouseId", req.SourceWarehouseId);
        p.Add("@TargetWarehouseId", req.TargetWarehouseId);
        p.Add("@ItemId", req.ItemId);
        p.Add("@LotId", req.LotId);
        p.Add("@Quantity", req.Quantity);
        p.Add("@ActorUserId", actorUserId);
        p.Add("@ActorUsername", actorUsername);
        p.Add("@CorrelationId", correlationId);
        p.Add("@TransactionNo", dbType: DbType.String, size: 40, direction: ParameterDirection.Output);

        await ExecuteSpAsync(conn, "dbo.usp_TransferStock", p);
        return p.Get<string>("@TransactionNo");
    }

    public async Task RecallLotAsync(int lotId, string reason, int actorUserId, string actorUsername, string? correlationId)
    {
        await using var conn = CreateConnection();
        var p = new DynamicParameters();
        p.Add("@LotId", lotId);
        p.Add("@Reason", reason);
        p.Add("@ActorUserId", actorUserId);
        p.Add("@ActorUsername", actorUsername);
        p.Add("@CorrelationId", correlationId);
        await ExecuteSpAsync(conn, "dbo.usp_RecallLot", p);
    }

    public async Task<int> CreateStockAdjustmentAsync(
        CreateAdjustmentRequest req, int actorUserId, string actorUsername, string? correlationId)
    {
        await using var conn = CreateConnection();
        const string getQtySql = @"
            SELECT QtyOnHand FROM dbo.StockBalances
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId;";
        var systemQty = await conn.QuerySingleOrDefaultAsync<decimal?>(getQtySql, req)
            ?? throw new HealthcareBusinessException(50002, "ERR_NOT_FOUND", StatusCodes.Status404NotFound,
                "Stock balance record not found for adjustment.");

        var adjNo = $"ADJ-{DateTime.UtcNow:yyyyMMddHHmmss}-{Guid.NewGuid().ToString("N")[..6].ToUpperInvariant()}";
        const string insertSql = @"
            INSERT INTO dbo.StockAdjustments (AdjustmentNo, WarehouseId, ItemId, LotId, SystemQty, CountedQty, Reason, RequestedByUserId)
            OUTPUT INSERTED.AdjustmentId
            VALUES (@AdjNo, @WarehouseId, @ItemId, @LotId, @SystemQty, @CountedQty, @Reason, @ActorUserId);";

        return await conn.ExecuteScalarAsync<int>(insertSql, new
        {
            AdjNo = adjNo, req.WarehouseId, req.ItemId, req.LotId,
            SystemQty = systemQty, req.CountedQty, req.Reason, ActorUserId = actorUserId
        });
    }

    public async Task DecideStockAdjustmentAsync(
        int adjustmentId, bool approve, int actorUserId, string actorUsername, string? correlationId)
    {
        await using var conn = CreateConnection();
        var p = new DynamicParameters();
        p.Add("@AdjustmentId", adjustmentId);
        p.Add("@Approve", approve);
        p.Add("@ActorUserId", actorUserId);
        p.Add("@ActorUsername", actorUsername);
        p.Add("@CorrelationId", correlationId);
        await ExecuteSpAsync(conn, "dbo.usp_ApproveStockAdjustment", p);
    }

    public async Task<IReadOnlyList<ReconciliationRowDto>> GetReconciliationDiscrepanciesAsync()
    {
        await using var conn = CreateConnection();
        const string sql = @"
            SELECT WarehouseId, WarehouseCode, ItemId, ItemCode, LotId, LotNumber,
                   BalanceQty, LedgerQty, DiscrepancyQty
            FROM dbo.vw_InventoryReconciliation
            WHERE DiscrepancyQty <> 0
            ORDER BY WarehouseCode, ItemCode, LotNumber;";
        return (await conn.QueryAsync<ReconciliationRowDto>(sql)).ToList();
    }

    public async Task<IReadOnlyList<AuditLogDto>> GetAuditLogsAsync(int page = 1, int pageSize = 50)
    {
        page = Math.Max(1, page);
        pageSize = Math.Clamp(pageSize, 1, 200);
        await using var conn = CreateConnection();
        const string sql = @"
            SELECT AuditLogId, EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson, CreatedAt
            FROM dbo.AuditLogs
            ORDER BY CreatedAt DESC, AuditLogId DESC
            OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY;";
        return (await conn.QueryAsync<AuditLogDto>(sql, new { Offset = (page - 1) * pageSize, PageSize = pageSize })).ToList();
    }

    private async Task ExecuteSpAsync(SqlConnection conn, string procName, DynamicParameters parameters)
    {
        try
        {
            await conn.ExecuteAsync(procName, parameters, commandType: CommandType.StoredProcedure);
        }
        catch (SqlException ex)
        {
            var (code, status) = MapSqlError(ex.Number);
            _logger.LogWarning("SQL Server error {Number} ({Code}) in {Proc}: {Message}",
                ex.Number, code, procName, ex.Message);
            throw new HealthcareBusinessException(ex.Number, code, status, ex.Message);
        }
    }

    private static (string Code, int StatusCode) MapSqlError(int number) => number switch
    {
        50001 or 50012 => ("ERR_INVALID_INPUT", StatusCodes.Status400BadRequest),
        50002 => ("ERR_NOT_FOUND", StatusCodes.Status404NotFound),
        50003 => ("ERR_INSUFFICIENT_STOCK", StatusCodes.Status409Conflict),
        50004 => ("ERR_EXPIRED_GOODS", StatusCodes.Status422UnprocessableEntity),
        50005 => ("ERR_SUPPLIER_MISMATCH", StatusCodes.Status422UnprocessableEntity),
        50009 or 50011 => ("ERR_INVALID_STATE", StatusCodes.Status409Conflict),
        50014 => ("ERR_DUPLICATE_REPLAY", StatusCodes.Status409Conflict),
        50050 => ("ERR_APPROVAL_SELF_DENIED", StatusCodes.Status403Forbidden),
        50099 => ("ERR_SIMULATED_LEDGER_FAILURE", StatusCodes.Status500InternalServerError),
        2601 or 2627 => ("ERR_UNIQUE_VIOLATION", StatusCodes.Status409Conflict),
        1205 => ("ERR_DEADLOCK_RETRYABLE", StatusCodes.Status409Conflict),
        _ => ("ERR_SQLSERVER", StatusCodes.Status500InternalServerError)
    };
}
