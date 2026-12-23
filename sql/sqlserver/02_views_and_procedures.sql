/* ============================================================================
 * MiniERP Healthcare Inventory Module - Views & Stored Procedures (T-SQL)
 * Demonstrates:
 *  - INNER JOIN, LEFT JOIN, GROUP BY, HAVING, CTE, Window Functions
 *  - Explicit transactions, UPDLOCK + HOLDLOCK, canonical lock ordering
 *  - FEFO allocation excluding expired/quarantined/recalled lots
 *  - Idempotency duplicate protection
 *  - Separation-of-duties enforcement on stock adjustments
 *  - Lot recall traceability and balance-vs-ledger reconciliation
 * ============================================================================ */

USE [MiniERP_Healthcare];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
 * VIEWS
 * ============================================================================ */
CREATE OR ALTER VIEW dbo.vw_CurrentStock
AS
SELECT
    w.WarehouseId,
    w.Code        AS WarehouseCode,
    w.Name        AS WarehouseName,
    i.ItemId,
    i.Code        AS ItemCode,
    i.Name        AS ItemName,
    c.Name        AS CategoryName,
    u.Code        AS UomCode,
    i.MinStockLevel,
    COALESCE(SUM(CASE WHEN l.Status = N'AVAILABLE' AND l.ExpiryDate >= CONVERT(DATE, SYSUTCDATETIME())
                      THEN sb.QtyOnHand ELSE 0 END), 0) AS EligibleQty,
    COALESCE(SUM(sb.QtyOnHand), 0) AS TotalQtyOnHand,
    COALESCE(SUM(sb.QtyReserved), 0) AS TotalQtyReserved,
    CASE
        WHEN COALESCE(SUM(CASE WHEN l.Status = N'AVAILABLE' AND l.ExpiryDate >= CONVERT(DATE, SYSUTCDATETIME())
                               THEN sb.QtyOnHand ELSE 0 END), 0) < i.MinStockLevel
        THEN CAST(1 AS BIT)
        ELSE CAST(0 AS BIT)
    END AS IsBelowMinStock
FROM dbo.MedicalItems i
INNER JOIN dbo.ItemCategories c ON c.CategoryId = i.CategoryId
INNER JOIN dbo.UnitsOfMeasure u ON u.UomId = i.UomId
CROSS JOIN dbo.Warehouses w
LEFT JOIN dbo.StockBalances sb ON sb.ItemId = i.ItemId AND sb.WarehouseId = w.WarehouseId
LEFT JOIN dbo.InventoryLots l ON l.LotId = sb.LotId
WHERE i.IsActive = 1 AND w.IsActive = 1
GROUP BY
    w.WarehouseId, w.Code, w.Name,
    i.ItemId, i.Code, i.Name, c.Name, u.Code, i.MinStockLevel;
GO

CREATE OR ALTER VIEW dbo.vw_NearExpiryLots
AS
SELECT
    l.LotId,
    l.LotNumber,
    i.ItemId,
    i.Code AS ItemCode,
    i.Name AS ItemName,
    w.WarehouseId,
    w.Code AS WarehouseCode,
    l.ExpiryDate,
    DATEDIFF(DAY, CONVERT(DATE, SYSUTCDATETIME()), l.ExpiryDate) AS DaysToExpiry,
    l.Status,
    l.QuarantineReason,
    sb.QtyOnHand,
    CASE
        WHEN l.ExpiryDate < CONVERT(DATE, SYSUTCDATETIME()) THEN N'EXPIRED'
        WHEN DATEDIFF(DAY, CONVERT(DATE, SYSUTCDATETIME()), l.ExpiryDate) <= 30 THEN N'CRITICAL_30D'
        WHEN DATEDIFF(DAY, CONVERT(DATE, SYSUTCDATETIME()), l.ExpiryDate) <= 90 THEN N'WARNING_90D'
        ELSE N'OK'
    END AS ExpiryBand
FROM dbo.InventoryLots l
INNER JOIN dbo.MedicalItems i ON i.ItemId = l.ItemId
INNER JOIN dbo.StockBalances sb ON sb.LotId = l.LotId
INNER JOIN dbo.Warehouses w ON w.WarehouseId = sb.WarehouseId
WHERE sb.QtyOnHand > 0;
GO

CREATE OR ALTER VIEW dbo.vw_InventoryReconciliation
AS
WITH LedgerTotals AS (
    SELECT
        t.WarehouseId,
        d.ItemId,
        d.LotId,
        SUM(d.QuantityDelta) AS LedgerQty
    FROM dbo.StockTransactions t
    INNER JOIN dbo.StockTransactionDetails d ON d.TransactionId = t.TransactionId
    GROUP BY t.WarehouseId, d.ItemId, d.LotId
)
SELECT
    sb.WarehouseId,
    w.Code AS WarehouseCode,
    sb.ItemId,
    i.Code AS ItemCode,
    sb.LotId,
    l.LotNumber,
    sb.QtyOnHand AS BalanceQty,
    COALESCE(lt.LedgerQty, 0) AS LedgerQty,
    sb.QtyOnHand - COALESCE(lt.LedgerQty, 0) AS DiscrepancyQty
FROM dbo.StockBalances sb
INNER JOIN dbo.Warehouses w ON w.WarehouseId = sb.WarehouseId
INNER JOIN dbo.MedicalItems i ON i.ItemId = sb.ItemId
INNER JOIN dbo.InventoryLots l ON l.LotId = sb.LotId
LEFT JOIN LedgerTotals lt
    ON lt.WarehouseId = sb.WarehouseId
   AND lt.ItemId = sb.ItemId
   AND lt.LotId = sb.LotId;
GO

/* ============================================================================
 * STORED PROCEDURE 1: usp_ReceiveGoods
 * Validates PO, supplier, expiry date, quantity, idempotency; inserts lot,
 * updates balance, writes immutable ledger & audit record atomically.
 * Error codes: 50001 invalid qty, 50002 not found, 50004 expired,
 *              50005 supplier mismatch, 50014 duplicate idempotency key.
 * ============================================================================ */
CREATE OR ALTER PROCEDURE dbo.usp_ReceiveGoods
    @WarehouseId     INT,
    @ItemId          INT,
    @SupplierId      INT = NULL,
    @PurchaseOrderId INT = NULL,
    @LotNumber       NVARCHAR(60),
    @ExpiryDate      DATE,
    @Quantity        DECIMAL(18,3),
    @UnitPrice       DECIMAL(18,2) = 0,
    @IdempotencyKey  NVARCHAR(100) = NULL,
    @ActorUserId     INT,
    @ActorUsername   NVARCHAR(60),
    @CorrelationId   NVARCHAR(64) = NULL,
    @Notes           NVARCHAR(500) = NULL,
    @TransactionNo   NVARCHAR(40) OUTPUT,
    @LotId           INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50001, 'ERR_INVALID_QTY: Quantity must be greater than zero.', 1;

    IF @LotNumber IS NULL OR LEN(LTRIM(RTRIM(@LotNumber))) = 0
        THROW 50012, 'ERR_INVALID_INPUT: LotNumber is required.', 1;

    IF @ExpiryDate < CONVERT(DATE, SYSUTCDATETIME())
        THROW 50004, 'ERR_EXPIRED_GOODS: Cannot receive already expired medical lot.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF @IdempotencyKey IS NOT NULL AND EXISTS (
            SELECT 1 FROM dbo.IdempotencyRecords WITH (UPDLOCK, HOLDLOCK)
            WHERE IdempotencyKey = @IdempotencyKey
        )
        BEGIN
            THROW 50014, 'ERR_DUPLICATE_REPLAY: Duplicate goods receipt submission detected.', 1;
        END

        IF NOT EXISTS (SELECT 1 FROM dbo.Warehouses WHERE WarehouseId = @WarehouseId AND IsActive = 1)
            THROW 50002, 'ERR_NOT_FOUND: Warehouse not found or inactive.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.MedicalItems WHERE ItemId = @ItemId AND IsActive = 1)
            THROW 50002, 'ERR_NOT_FOUND: Medical item not found or inactive.', 1;

        IF @PurchaseOrderId IS NOT NULL
        BEGIN
            DECLARE @PoSupplierId INT, @PoStatus NVARCHAR(30);
            SELECT @PoSupplierId = SupplierId, @PoStatus = Status
            FROM dbo.PurchaseOrders WITH (UPDLOCK, HOLDLOCK)
            WHERE PurchaseOrderId = @PurchaseOrderId;

            IF @PoSupplierId IS NULL
                THROW 50002, 'ERR_NOT_FOUND: Purchase order not found.', 1;
            IF @PoStatus IN (N'CANCELLED', N'COMPLETED')
                THROW 50009, 'ERR_PURCHASE_ORDER_STATE: Purchase order cannot receive goods in current state.', 1;
            IF @SupplierId IS NOT NULL AND @PoSupplierId <> @SupplierId
                THROW 50005, 'ERR_SUPPLIER_MISMATCH: Supplied vendor does not match purchase order.', 1;
            SET @SupplierId = @PoSupplierId;
        END

        SELECT @LotId = LotId
        FROM dbo.InventoryLots WITH (UPDLOCK, HOLDLOCK)
        WHERE ItemId = @ItemId AND LotNumber = LTRIM(RTRIM(@LotNumber));

        IF @LotId IS NULL
        BEGIN
            INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
            VALUES (@ItemId, @SupplierId, LTRIM(RTRIM(@LotNumber)), @ExpiryDate, N'AVAILABLE');
            SET @LotId = SCOPE_IDENTITY();
        END

        DECLARE @NewBalance DECIMAL(18,3);
        IF EXISTS (
            SELECT 1 FROM dbo.StockBalances WITH (UPDLOCK, HOLDLOCK)
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId
        )
        BEGIN
            UPDATE dbo.StockBalances
            SET QtyOnHand = QtyOnHand + @Quantity,
                UpdatedAt = SYSUTCDATETIME()
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId;

            SELECT @NewBalance = QtyOnHand
            FROM dbo.StockBalances
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.StockBalances (WarehouseId, ItemId, LotId, QtyOnHand, QtyReserved)
            VALUES (@WarehouseId, @ItemId, @LotId, @Quantity, 0);
            SET @NewBalance = @Quantity;
        END

        SET @TransactionNo = CONCAT(N'GR-', FORMAT(SYSUTCDATETIME(), 'yyyyMMddHHmmss'), N'-', RIGHT(CONVERT(NVARCHAR(36), NEWID()), 6));

        INSERT INTO dbo.StockTransactions (
            TransactionNo, TransactionType, WarehouseId, ReferenceType, ReferenceNo,
            IdempotencyKey, CreatedByUserId, Notes
        )
        VALUES (
            @TransactionNo, N'RECEIPT', @WarehouseId,
            CASE WHEN @PurchaseOrderId IS NOT NULL THEN N'PURCHASE_ORDER' ELSE N'DIRECT_RECEIPT' END,
            CASE WHEN @PurchaseOrderId IS NOT NULL THEN CONVERT(NVARCHAR(40), @PurchaseOrderId) ELSE @LotNumber END,
            @IdempotencyKey, @ActorUserId, @Notes
        );

        DECLARE @TxId BIGINT = SCOPE_IDENTITY();

        INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter, UnitPrice)
        VALUES (@TxId, @ItemId, @LotId, @Quantity, @NewBalance, @UnitPrice);

        IF @PurchaseOrderId IS NOT NULL AND EXISTS (
            SELECT 1 FROM dbo.PurchaseOrderDetails
            WHERE PurchaseOrderId = @PurchaseOrderId AND ItemId = @ItemId
        )
        BEGIN
            UPDATE dbo.PurchaseOrderDetails
            SET ReceivedQty = ReceivedQty + @Quantity
            WHERE PurchaseOrderId = @PurchaseOrderId AND ItemId = @ItemId;

            IF NOT EXISTS (
                SELECT 1 FROM dbo.PurchaseOrderDetails
                WHERE PurchaseOrderId = @PurchaseOrderId AND ReceivedQty < OrderedQty
            )
                UPDATE dbo.PurchaseOrders SET Status = N'COMPLETED' WHERE PurchaseOrderId = @PurchaseOrderId;
            ELSE
                UPDATE dbo.PurchaseOrders SET Status = N'PARTIALLY_RECEIVED' WHERE PurchaseOrderId = @PurchaseOrderId;
        END

        INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
        VALUES (
            N'GOODS_RECEIPT', N'STOCK_TRANSACTION', @TransactionNo, @ActorUsername, @CorrelationId,
            CONCAT(N'{"itemId":', @ItemId, N',"lotId":', @LotId, N',"qty":', @Quantity, N',"balanceAfter":', @NewBalance, N'}')
        );

        IF @IdempotencyKey IS NOT NULL
        BEGIN
            INSERT INTO dbo.IdempotencyRecords (IdempotencyKey, Operation, RequestHash, StatusCode, ResponseJson, CreatedByUserId)
            VALUES (
                @IdempotencyKey, N'GOODS_RECEIPT',
                CONVERT(NVARCHAR(64), HASHBYTES('SHA2_256', CONCAT(@WarehouseId, '|', @ItemId, '|', @LotNumber, '|', @Quantity)), 2),
                201,
                CONCAT(N'{"transactionNo":"', @TransactionNo, N'","lotId":', @LotId, N'}'),
                @ActorUserId
            );
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/* ============================================================================
 * STORED PROCEDURE 2: usp_IssueStockFefo
 * FEFO allocation under UPDLOCK, HOLDLOCK with deterministic lock ordering
 * (ExpiryDate ASC, LotId ASC) to prevent negative stock and minimize deadlocks.
 * Excludes EXPIRED, QUARANTINE, RECALLED, DEPLETED lots.
 * ============================================================================ */
CREATE OR ALTER PROCEDURE dbo.usp_IssueStockFefo
    @WarehouseId     INT,
    @ItemId          INT,
    @DepartmentId    INT = NULL,
    @Quantity        DECIMAL(18,3),
    @AllowPartial    BIT = 0,
    @ReferenceNo     NVARCHAR(60) = NULL,
    @IdempotencyKey  NVARCHAR(100) = NULL,
    @ActorUserId     INT,
    @ActorUsername   NVARCHAR(60),
    @CorrelationId   NVARCHAR(64) = NULL,
    @Notes           NVARCHAR(500) = NULL,
    @SimulateLedgerFailure BIT = 0,
    @TransactionNo   NVARCHAR(40) OUTPUT,
    @IssuedQty       DECIMAL(18,3) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50001, 'ERR_INVALID_QTY: Issue quantity must be greater than zero.', 1;

    DECLARE @Today DATE = CONVERT(DATE, SYSUTCDATETIME());
    DECLARE @Remaining DECIMAL(18,3) = @Quantity;
    SET @IssuedQty = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF @IdempotencyKey IS NOT NULL AND EXISTS (
            SELECT 1 FROM dbo.IdempotencyRecords WITH (UPDLOCK, HOLDLOCK)
            WHERE IdempotencyKey = @IdempotencyKey
        )
        BEGIN
            THROW 50014, 'ERR_DUPLICATE_REPLAY: Duplicate stock issue submission detected.', 1;
        END

        DECLARE @EligibleTotal DECIMAL(18,3);
        SELECT @EligibleTotal = COALESCE(SUM(sb.QtyOnHand - sb.QtyReserved), 0)
        FROM dbo.StockBalances sb WITH (UPDLOCK, HOLDLOCK)
        INNER JOIN dbo.InventoryLots l WITH (UPDLOCK, HOLDLOCK) ON l.LotId = sb.LotId
        WHERE sb.WarehouseId = @WarehouseId
          AND sb.ItemId = @ItemId
          AND sb.QtyOnHand > sb.QtyReserved
          AND l.Status = N'AVAILABLE'
          AND l.ExpiryDate >= @Today;

        IF @EligibleTotal = 0 OR (@AllowPartial = 0 AND @EligibleTotal < @Quantity)
            THROW 50003, 'ERR_INSUFFICIENT_STOCK: Insufficient eligible non-expired stock for FEFO issue.', 1;

        SET @TransactionNo = CONCAT(N'IS-', FORMAT(SYSUTCDATETIME(), 'yyyyMMddHHmmss'), N'-', RIGHT(CONVERT(NVARCHAR(36), NEWID()), 6));

        INSERT INTO dbo.StockTransactions (
            TransactionNo, TransactionType, WarehouseId, DepartmentId,
            ReferenceType, ReferenceNo, IdempotencyKey, CreatedByUserId, Notes
        )
        VALUES (
            @TransactionNo, N'ISSUE', @WarehouseId, @DepartmentId,
            N'DEPARTMENT_ISSUE', @ReferenceNo, @IdempotencyKey, @ActorUserId, @Notes
        );

        DECLARE @TxId BIGINT = SCOPE_IDENTITY();
        DECLARE @LotId INT, @AvailableQty DECIMAL(18,3), @AllocQty DECIMAL(18,3), @BalanceAfter DECIMAL(18,3);

        DECLARE fefo_cursor CURSOR LOCAL FAST_FORWARD FOR
            SELECT sb.LotId, (sb.QtyOnHand - sb.QtyReserved) AS AvailableQty
            FROM dbo.StockBalances sb WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.InventoryLots l WITH (UPDLOCK, HOLDLOCK) ON l.LotId = sb.LotId
            WHERE sb.WarehouseId = @WarehouseId
              AND sb.ItemId = @ItemId
              AND (sb.QtyOnHand - sb.QtyReserved) > 0
              AND l.Status = N'AVAILABLE'
              AND l.ExpiryDate >= @Today
            ORDER BY l.ExpiryDate ASC, l.ReceivedAt ASC, l.LotId ASC;

        OPEN fefo_cursor;
        FETCH NEXT FROM fefo_cursor INTO @LotId, @AvailableQty;

        WHILE @@FETCH_STATUS = 0 AND @Remaining > 0
        BEGIN
            SET @AllocQty = CASE WHEN @AvailableQty >= @Remaining THEN @Remaining ELSE @AvailableQty END;

            UPDATE dbo.StockBalances
            SET QtyOnHand = QtyOnHand - @AllocQty,
                UpdatedAt = SYSUTCDATETIME()
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId;

            SELECT @BalanceAfter = QtyOnHand
            FROM dbo.StockBalances
            WHERE WarehouseId = @WarehouseId AND ItemId = @ItemId AND LotId = @LotId;

            IF @BalanceAfter = 0
                UPDATE dbo.InventoryLots SET Status = N'DEPLETED' WHERE LotId = @LotId AND Status = N'AVAILABLE';

            IF @SimulateLedgerFailure = 1
                THROW 50099, 'ERR_SIMULATED_LEDGER_FAILURE: Forced ledger write failure for rollback test.', 1;

            INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter)
            VALUES (@TxId, @ItemId, @LotId, -@AllocQty, @BalanceAfter);

            SET @IssuedQty = @IssuedQty + @AllocQty;
            SET @Remaining = @Remaining - @AllocQty;

            FETCH NEXT FROM fefo_cursor INTO @LotId, @AvailableQty;
        END

        CLOSE fefo_cursor;
        DEALLOCATE fefo_cursor;

        INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
        VALUES (
            N'STOCK_ISSUE_FEFO', N'STOCK_TRANSACTION', @TransactionNo, @ActorUsername, @CorrelationId,
            CONCAT(N'{"itemId":', @ItemId, N',"requested":', @Quantity, N',"issued":', @IssuedQty, N'}')
        );

        IF @IdempotencyKey IS NOT NULL
        BEGIN
            INSERT INTO dbo.IdempotencyRecords (IdempotencyKey, Operation, RequestHash, StatusCode, ResponseJson, CreatedByUserId)
            VALUES (
                @IdempotencyKey, N'STOCK_ISSUE_FEFO',
                CONVERT(NVARCHAR(64), HASHBYTES('SHA2_256', CONCAT(@WarehouseId, '|', @ItemId, '|', @Quantity)), 2),
                200,
                CONCAT(N'{"transactionNo":"', @TransactionNo, N'","issuedQty":', @IssuedQty, N'}'),
                @ActorUserId
            );
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF CURSOR_STATUS('local', 'fefo_cursor') >= 0
        BEGIN
            CLOSE fefo_cursor;
            DEALLOCATE fefo_cursor;
        END
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/* ============================================================================
 * STORED PROCEDURE 3: usp_TransferStock
 * Atomic debit source warehouse and credit destination warehouse.
 * ============================================================================ */
CREATE OR ALTER PROCEDURE dbo.usp_TransferStock
    @SourceWarehouseId INT,
    @TargetWarehouseId INT,
    @ItemId            INT,
    @LotId             INT,
    @Quantity          DECIMAL(18,3),
    @ActorUserId       INT,
    @ActorUsername     NVARCHAR(60),
    @CorrelationId     NVARCHAR(64) = NULL,
    @TransactionNo     NVARCHAR(40) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @SourceWarehouseId = @TargetWarehouseId
        THROW 50012, 'ERR_INVALID_INPUT: Source and target warehouses must differ.', 1;
    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50001, 'ERR_INVALID_QTY: Transfer quantity must be positive.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @SrcQty DECIMAL(18,3), @DstQty DECIMAL(18,3);
        -- Lock warehouses in ascending ID order to reduce deadlock risk
        IF @SourceWarehouseId < @TargetWarehouseId
        BEGIN
            SELECT @SrcQty = QtyOnHand - QtyReserved FROM dbo.StockBalances WITH (UPDLOCK, HOLDLOCK)
            WHERE WarehouseId = @SourceWarehouseId AND ItemId = @ItemId AND LotId = @LotId;
            SELECT @DstQty = QtyOnHand FROM dbo.StockBalances WITH (UPDLOCK, HOLDLOCK)
            WHERE WarehouseId = @TargetWarehouseId AND ItemId = @ItemId AND LotId = @LotId;
        END
        ELSE
        BEGIN
            SELECT @DstQty = QtyOnHand FROM dbo.StockBalances WITH (UPDLOCK, HOLDLOCK)
            WHERE WarehouseId = @TargetWarehouseId AND ItemId = @ItemId AND LotId = @LotId;
            SELECT @SrcQty = QtyOnHand - QtyReserved FROM dbo.StockBalances WITH (UPDLOCK, HOLDLOCK)
            WHERE WarehouseId = @SourceWarehouseId AND ItemId = @ItemId AND LotId = @LotId;
        END

        IF @SrcQty IS NULL OR @SrcQty < @Quantity
            THROW 50003, 'ERR_INSUFFICIENT_STOCK: Source warehouse lacks available stock.', 1;

        UPDATE dbo.StockBalances
        SET QtyOnHand = QtyOnHand - @Quantity, UpdatedAt = SYSUTCDATETIME()
        WHERE WarehouseId = @SourceWarehouseId AND ItemId = @ItemId AND LotId = @LotId;

        IF @DstQty IS NULL
            INSERT INTO dbo.StockBalances (WarehouseId, ItemId, LotId, QtyOnHand, QtyReserved)
            VALUES (@TargetWarehouseId, @ItemId, @LotId, @Quantity, 0);
        ELSE
            UPDATE dbo.StockBalances
            SET QtyOnHand = QtyOnHand + @Quantity, UpdatedAt = SYSUTCDATETIME()
            WHERE WarehouseId = @TargetWarehouseId AND ItemId = @ItemId AND LotId = @LotId;

        SET @TransactionNo = CONCAT(N'TR-', FORMAT(SYSUTCDATETIME(), 'yyyyMMddHHmmss'), N'-', RIGHT(CONVERT(NVARCHAR(36), NEWID()), 6));

        INSERT INTO dbo.StockTransactions (TransactionNo, TransactionType, WarehouseId, TargetWarehouseId, CreatedByUserId)
        VALUES (@TransactionNo, N'TRANSFER_OUT', @SourceWarehouseId, @TargetWarehouseId, @ActorUserId);
        DECLARE @OutTxId BIGINT = SCOPE_IDENTITY();
        INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter)
        VALUES (@OutTxId, @ItemId, @LotId, -@Quantity, @SrcQty - @Quantity);

        INSERT INTO dbo.StockTransactions (TransactionNo, TransactionType, WarehouseId, TargetWarehouseId, ReferenceNo, CreatedByUserId)
        VALUES (CONCAT(@TransactionNo, N'-IN'), N'TRANSFER_IN', @TargetWarehouseId, @SourceWarehouseId, @TransactionNo, @ActorUserId);
        DECLARE @InTxId BIGINT = SCOPE_IDENTITY();
        INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter)
        VALUES (@InTxId, @ItemId, @LotId, @Quantity, COALESCE(@DstQty, 0) + @Quantity);

        INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
        VALUES (N'STOCK_TRANSFER', N'STOCK_TRANSACTION', @TransactionNo, @ActorUsername, @CorrelationId,
                CONCAT(N'{"src":', @SourceWarehouseId, N',"dst":', @TargetWarehouseId, N',"itemId":', @ItemId, N',"qty":', @Quantity, N'}'));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/* ============================================================================
 * STORED PROCEDURE 4: usp_RecallLot
 * Scenario 11: Marks lot RECALLED, blocks issuance, creates notifications.
 * ============================================================================ */
CREATE OR ALTER PROCEDURE dbo.usp_RecallLot
    @LotId         INT,
    @Reason        NVARCHAR(300),
    @ActorUserId   INT,
    @ActorUsername NVARCHAR(60),
    @CorrelationId NVARCHAR(64) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM dbo.InventoryLots WITH (UPDLOCK, HOLDLOCK) WHERE LotId = @LotId)
            THROW 50002, 'ERR_NOT_FOUND: Lot not found.', 1;

        UPDATE dbo.InventoryLots
        SET Status = N'RECALLED',
            QuarantineReason = @Reason
        WHERE LotId = @LotId;

        INSERT INTO dbo.Notifications (EventType, Severity, DepartmentId, Title, Message)
        SELECT DISTINCT
            N'LOT_RECALL', N'CRITICAL', t.DepartmentId,
            CONCAT(N'Thu hoi lo vat tu #', @LotId),
            CONCAT(N'Lo bi thu hoi. Ly do: ', COALESCE(@Reason, N'N/A'))
        FROM dbo.StockTransactionDetails d
        INNER JOIN dbo.StockTransactions t ON t.TransactionId = d.TransactionId
        WHERE d.LotId = @LotId AND t.DepartmentId IS NOT NULL;

        INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
        VALUES (N'LOT_RECALLED', N'INVENTORY_LOT', CONVERT(NVARCHAR(40), @LotId), @ActorUsername, @CorrelationId,
                CONCAT(N'{"reason":"', REPLACE(COALESCE(@Reason, N''), '"', '\"'), N'"}'));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

/* ============================================================================
 * STORED PROCEDURE 5: usp_ApproveStockAdjustment
 * Scenario 5: Enforces separation of duties (no self-approval) and posts ledger.
 * ============================================================================ */
CREATE OR ALTER PROCEDURE dbo.usp_ApproveStockAdjustment
    @AdjustmentId  INT,
    @Approve       BIT,
    @ActorUserId   INT,
    @ActorUsername NVARCHAR(60),
    @CorrelationId NVARCHAR(64) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @ReqBy INT, @Status NVARCHAR(20), @WhId INT, @ItemId INT, @LotId INT, @CountedQty DECIMAL(18,3), @SystemQty DECIMAL(18,3);
        SELECT @ReqBy = RequestedByUserId, @Status = Status, @WhId = WarehouseId,
               @ItemId = ItemId, @LotId = LotId, @CountedQty = CountedQty, @SystemQty = SystemQty
        FROM dbo.StockAdjustments WITH (UPDLOCK, HOLDLOCK)
        WHERE AdjustmentId = @AdjustmentId;

        IF @ReqBy IS NULL
            THROW 50002, 'ERR_NOT_FOUND: Stock adjustment not found.', 1;
        IF @Status <> N'PENDING'
            THROW 50011, 'ERR_AUTOMATION_STATE: Adjustment is not pending approval.', 1;
        IF @ReqBy = @ActorUserId
        BEGIN
            INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
            VALUES (N'SECURITY_SELF_APPROVAL_DENIED', N'STOCK_ADJUSTMENT', CONVERT(NVARCHAR(40), @AdjustmentId), @ActorUsername, @CorrelationId, N'{"reason":"separation_of_duties"}');
            THROW 50050, 'ERR_APPROVAL_SELF_DENIED: Requester cannot approve their own stock adjustment.', 1;
        END

        IF @Approve = 0
        BEGIN
            UPDATE dbo.StockAdjustments
            SET Status = N'REJECTED', ApprovedByUserId = @ActorUserId, DecidedAt = SYSUTCDATETIME()
            WHERE AdjustmentId = @AdjustmentId;
        END
        ELSE
        BEGIN
            DECLARE @Delta DECIMAL(18,3) = @CountedQty - @SystemQty;
            UPDATE dbo.StockBalances
            SET QtyOnHand = @CountedQty, UpdatedAt = SYSUTCDATETIME()
            WHERE WarehouseId = @WhId AND ItemId = @ItemId AND LotId = @LotId;

            DECLARE @TxNo NVARCHAR(40) = CONCAT(N'AD-', FORMAT(SYSUTCDATETIME(), 'yyyyMMddHHmmss'), N'-', RIGHT(CONVERT(NVARCHAR(36), NEWID()), 6));
            INSERT INTO dbo.StockTransactions (TransactionNo, TransactionType, WarehouseId, ReferenceType, ReferenceNo, CreatedByUserId)
            VALUES (@TxNo, N'ADJUSTMENT', @WhId, N'STOCK_ADJUSTMENT', CONVERT(NVARCHAR(40), @AdjustmentId), @ActorUserId);
            DECLARE @TxId BIGINT = SCOPE_IDENTITY();

            IF @Delta <> 0
                INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter)
                VALUES (@TxId, @ItemId, @LotId, @Delta, @CountedQty);

            UPDATE dbo.StockAdjustments
            SET Status = N'POSTED', ApprovedByUserId = @ActorUserId, DecidedAt = SYSUTCDATETIME()
            WHERE AdjustmentId = @AdjustmentId;
        END

        INSERT INTO dbo.AuditLogs (EventType, EntityType, EntityKey, ActorUsername, CorrelationId, DetailsJson)
        VALUES (CASE WHEN @Approve = 1 THEN N'ADJUSTMENT_APPROVED' ELSE N'ADJUSTMENT_REJECTED' END,
                N'STOCK_ADJUSTMENT', CONVERT(NVARCHAR(40), @AdjustmentId), @ActorUsername, @CorrelationId, NULL);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

PRINT 'Views and stored procedures created/verified successfully.';
GO
