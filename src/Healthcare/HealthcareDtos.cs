namespace MiniERP.Api.Healthcare;

public sealed record HealthcareAuthRequest(string Username, string Password);
public sealed record HealthcareUserDto(int UserId, string Username, string FullName, string? DepartmentCode, IReadOnlyList<string> Roles);
public sealed record HealthcareAuthResult(HealthcareUserDto User, string PasswordHash);

public sealed record MedicalItemDto(
    int ItemId, string Code, string Name, string CategoryName, string UomCode,
    bool IsConsumable, decimal MinStockLevel, decimal EligibleQty, decimal TotalQtyOnHand, bool IsBelowMinStock);

public sealed record LotSummaryDto(
    int LotId, string LotNumber, int ItemId, string ItemCode, string ItemName,
    string WarehouseCode, DateTime ExpiryDate, int DaysToExpiry, string Status,
    string? QuarantineReason, decimal QtyOnHand, string ExpiryBand);

public sealed record GoodsReceiptRequest(
    int WarehouseId, int ItemId, int? SupplierId, int? PurchaseOrderId,
    string LotNumber, DateTime ExpiryDate, decimal Quantity, decimal UnitPrice = 0,
    string? IdempotencyKey = null, string? Notes = null);

public sealed record GoodsReceiptResponse(string TransactionNo, int LotId, string Status);

public sealed record IssueStockRequest(
    int WarehouseId, int ItemId, int? DepartmentId, decimal Quantity,
    bool AllowPartial = false, string? ReferenceNo = null,
    string? IdempotencyKey = null, string? Notes = null);

public sealed record IssueStockResponse(string TransactionNo, decimal IssuedQty, string AllocationStrategy = "FEFO");

public sealed record TransferStockRequest(
    int SourceWarehouseId, int TargetWarehouseId, int ItemId, int LotId, decimal Quantity);

public sealed record RecallLotRequest(string Reason);

public sealed record CreateAdjustmentRequest(
    int WarehouseId, int ItemId, int LotId, decimal CountedQty, string Reason);

public sealed record DecideAdjustmentRequest(bool Approve);

public sealed record DepartmentRequestCreateDto(
    int DepartmentId, int WarehouseId, DateTime? NeededByDate, string? Notes,
    IReadOnlyList<DepartmentRequestLineDto> Items);

public sealed record DepartmentRequestLineDto(int ItemId, decimal RequestedQty);

public sealed record ReconciliationRowDto(
    int WarehouseId, string WarehouseCode, int ItemId, string ItemCode,
    int LotId, string LotNumber, decimal BalanceQty, decimal LedgerQty, decimal DiscrepancyQty);

public sealed record AuditLogDto(
    long AuditLogId, string EventType, string EntityType, string? EntityKey,
    string ActorUsername, string? CorrelationId, string? DetailsJson, DateTime CreatedAt);

public sealed class HealthcareBusinessException : Exception
{
    public HealthcareBusinessException(int sqlErrorNumber, string businessCode, int statusCode, string message)
        : base(message)
    {
        SqlErrorNumber = sqlErrorNumber;
        BusinessCode = businessCode;
        StatusCode = statusCode;
    }

    public int SqlErrorNumber { get; }
    public string BusinessCode { get; }
    public int StatusCode { get; }
}
