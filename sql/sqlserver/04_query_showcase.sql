/* ============================================================================
 * MiniERP Healthcare Inventory - Runnable T-SQL Query Showcase
 * Demonstrates core SQL Server interview topics directly against
 * MiniERP_Healthcare schema.
 * ============================================================================ */

USE [MiniERP_Healthcare];
GO

-- 1. INNER JOIN + LEFT JOIN: All medical items with eligible stock (even if 0)
SELECT
    i.Code AS ItemCode,
    i.Name AS ItemName,
    c.Name AS CategoryName,
    COALESCE(SUM(CASE WHEN l.Status = N'AVAILABLE' AND l.ExpiryDate >= CONVERT(DATE, SYSUTCDATETIME())
                      THEN sb.QtyOnHand ELSE 0 END), 0) AS EligibleQty,
    i.MinStockLevel
FROM dbo.MedicalItems i
INNER JOIN dbo.ItemCategories c ON c.CategoryId = i.CategoryId
LEFT JOIN dbo.StockBalances sb ON sb.ItemId = i.ItemId
LEFT JOIN dbo.InventoryLots l ON l.LotId = sb.LotId
GROUP BY i.Code, i.Name, c.Name, i.MinStockLevel
ORDER BY i.Code;
GO

-- 2. GROUP BY + HAVING: Low-stock alerts
SELECT
    i.Code,
    i.Name,
    COALESCE(SUM(sb.QtyOnHand), 0) AS TotalQty,
    i.MinStockLevel
FROM dbo.MedicalItems i
LEFT JOIN dbo.StockBalances sb ON sb.ItemId = i.ItemId
GROUP BY i.Code, i.Name, i.MinStockLevel
HAVING COALESCE(SUM(sb.QtyOnHand), 0) < i.MinStockLevel;
GO

-- 3. CTE + Window Function (ROW_NUMBER / Running Total): FEFO Pick Plan
WITH EligibleLots AS (
    SELECT
        i.Code AS ItemCode,
        l.LotNumber,
        l.ExpiryDate,
        sb.QtyOnHand - sb.QtyReserved AS AvailableQty,
        ROW_NUMBER() OVER (PARTITION BY i.ItemId ORDER BY l.ExpiryDate ASC, l.ReceivedAt ASC, l.LotId ASC) AS FefoRank,
        SUM(sb.QtyOnHand - sb.QtyReserved) OVER (
            PARTITION BY i.ItemId
            ORDER BY l.ExpiryDate ASC, l.ReceivedAt ASC, l.LotId ASC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS RunningAvailableQty
    FROM dbo.InventoryLots l
    INNER JOIN dbo.StockBalances sb ON sb.LotId = l.LotId
    INNER JOIN dbo.MedicalItems i ON i.ItemId = l.ItemId
    WHERE l.Status = N'AVAILABLE'
      AND l.ExpiryDate >= CONVERT(DATE, SYSUTCDATETIME())
      AND (sb.QtyOnHand - sb.QtyReserved) > 0
)
SELECT * FROM EligibleLots ORDER BY ItemCode, FefoRank;
GO

-- 4. Pagination with OFFSET ... FETCH NEXT
DECLARE @Page INT = 1, @PageSize INT = 20;
SELECT
    t.TransactionNo,
    t.TransactionType,
    w.Code AS WarehouseCode,
    t.ReferenceNo,
    t.CreatedAt
FROM dbo.StockTransactions t
INNER JOIN dbo.Warehouses w ON w.WarehouseId = t.WarehouseId
ORDER BY t.CreatedAt DESC, t.TransactionId DESC
OFFSET (@Page - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
GO

-- 5. Reconciliation check (Balance vs Immutable Ledger)
SELECT * FROM dbo.vw_InventoryReconciliation WHERE DiscrepancyQty <> 0;
GO

-- 6. Execution plan & IO statistics sample (toggle in SSMS with Ctrl+M)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
SELECT LotId, LotNumber, ExpiryDate, Status
FROM dbo.InventoryLots
WHERE ItemId = 1 AND Status = N'AVAILABLE' AND ExpiryDate >= CONVERT(DATE, SYSUTCDATETIME())
ORDER BY ExpiryDate ASC, ReceivedAt ASC;
SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO
