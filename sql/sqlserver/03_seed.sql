/* ============================================================================
 * MiniERP Healthcare Inventory Module - Synthetic Seed Data (SQL Server)
 * All users, departments, suppliers, medical items, and lots are synthetic
 * portfolio simulation data. No real patient or hospital data is used.
 *
 * Demo accounts (for disposable local/test DB only):
 *   hc_admin       / DemoAdmin2026!   (ADMIN)
 *   hc_warehouse   / DemoWare2026!    (WAREHOUSE)
 *   hc_procurement / DemoProc2026!    (PROCUREMENT)
 *   hc_dept        / DemoDept2026!    (DEPARTMENT_HEAD)
 *   hc_approver    / DemoAppr2026!    (APPROVER)
 *   hc_auditor     / DemoAudit2026!   (AUDITOR)
 * ============================================================================ */

USE [MiniERP_Healthcare];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;

/* 1. Departments */
MERGE dbo.Departments AS tgt
USING (VALUES
    (N'KHO-TRUNG-TAM', N'Kho Vat Tu Trung Tam'),
    (N'KHOA-CAP-CUU',  N'Khoa Cap Cuu'),
    (N'KHOA-NOI',      N'Khoa Noi Tong Quat'),
    (N'KHOA-NGOAI',    N'Khoa Ngoai Tong Quat'),
    (N'KHOA-SAN',      N'Khoa San'),
    (N'KHOA-NHI',      N'Khoa Nhi'),
    (N'KHOA-DUOC',     N'Khoa Duoc')
) AS src(Code, Name)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name) VALUES (src.Code, src.Name);
GO

/* 2. Roles */
MERGE dbo.Roles AS tgt
USING (VALUES
    (N'ADMIN',           N'Quan tri he thong',       N'Full healthcare inventory administration'),
    (N'WAREHOUSE',       N'Nhan vien kho',           N'Receive, issue, transfer, count inventory'),
    (N'PROCUREMENT',     N'Nhan vien mua hang',      N'Manage suppliers and purchase orders'),
    (N'DEPARTMENT_HEAD', N'Truong khoa',             N'Create and confirm department requests'),
    (N'APPROVER',        N'Nguoi phe duyet',         N'Approve requests and stock adjustments'),
    (N'AUDITOR',         N'Kiem toan noi bo',        N'Read-only audit logs and reconciliation reports')
) AS src(Code, Name, Description)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name, Description) VALUES (src.Code, src.Name, src.Description);
GO

/* 3. Users (PBKDF2 SHA-256 210,000 iterations) */
DECLARE @DeptKho INT = (SELECT DepartmentId FROM dbo.Departments WHERE Code = N'KHO-TRUNG-TAM');
DECLARE @DeptCapCuu INT = (SELECT DepartmentId FROM dbo.Departments WHERE Code = N'KHOA-CAP-CUU');
DECLARE @DeptDuoc INT = (SELECT DepartmentId FROM dbo.Departments WHERE Code = N'KHOA-DUOC');

MERGE dbo.Users AS tgt
USING (VALUES
    (N'hc_admin',       N'pbkdf2$210000$E+RyANlmWUynGmcDs7zxGg==$wcbRYgBJVZrgXnxCopqEOHwoQ6/usjxOiEcbnHKffUE=', N'Nguyen Minh Quan (Admin)',      N'admin@hv-sim.local', @DeptKho),
    (N'hc_warehouse',   N'pbkdf2$210000$NtJzcZcU4BBb1NV0H/3uNg==$JqMq6EsLMknJIXrqI4/oDJuVAJvb6mtB1V5Z33b9Xks=', N'Tran Thi Lan (Thu kho)',        N'warehouse@hv-sim.local', @DeptKho),
    (N'hc_procurement', N'pbkdf2$210000$1vrVje+66UhJmVaI2rB4Mw==$OW5ZG9kCddA6laXP4HDV4ilcraXuKpExKRQl0/y+xh8=', N'Le Hoang Nam (Mua hang)',       N'procurement@hv-sim.local', @DeptKho),
    (N'hc_dept',        N'pbkdf2$210000$C0ib8tyTaJZGWi7HTHqMFA==$ln4aQEHkxdyIUtfZU39ArOqI7fJkeWKWTLwHCE8XsQU=', N'Pham Thi Hoa (Khoa Cap Cuu)',   N'dept@hv-sim.local', @DeptCapCuu),
    (N'hc_approver',    N'pbkdf2$210000$d7FU9zCjvEQZBFh3zBer7g==$vRI7zrOvikye4NDl1XPDGmKrq2RWIyzDciABvFxyoKU=', N'Vo Van Hung (Phe duyet)',       N'approver@hv-sim.local', @DeptDuoc),
    (N'hc_auditor',     N'pbkdf2$210000$+sCdXW/Y7ovJ4kP3f32oWw==$ph2i618gyRLeDs1S9gpwFq0/Fp4/hRXyEQIyJ81E/VU=', N'Do Thi Mai (Kiem toan)',        N'auditor@hv-sim.local', @DeptDuoc)
) AS src(Username, PasswordHash, FullName, Email, DepartmentId)
ON tgt.Username = src.Username
WHEN NOT MATCHED THEN
    INSERT (Username, PasswordHash, FullName, Email, DepartmentId)
    VALUES (src.Username, src.PasswordHash, src.FullName, src.Email, src.DepartmentId);

INSERT INTO dbo.UserRoles (UserId, RoleId)
SELECT u.UserId, r.RoleId
FROM (VALUES
    (N'hc_admin', N'ADMIN'),
    (N'hc_warehouse', N'WAREHOUSE'),
    (N'hc_procurement', N'PROCUREMENT'),
    (N'hc_dept', N'DEPARTMENT_HEAD'),
    (N'hc_approver', N'APPROVER'),
    (N'hc_auditor', N'AUDITOR')
) AS m(Username, RoleCode)
INNER JOIN dbo.Users u ON u.Username = m.Username
INNER JOIN dbo.Roles r ON r.Code = m.RoleCode
WHERE NOT EXISTS (
    SELECT 1 FROM dbo.UserRoles ur WHERE ur.UserId = u.UserId AND ur.RoleId = r.RoleId
);
GO

/* 4. Warehouses & Storage Locations */
DECLARE @DeptKhoId INT = (SELECT DepartmentId FROM dbo.Departments WHERE Code = N'KHO-TRUNG-TAM');
DECLARE @DeptCcId  INT = (SELECT DepartmentId FROM dbo.Departments WHERE Code = N'KHOA-CAP-CUU');

MERGE dbo.Warehouses AS tgt
USING (VALUES
    (N'WH-CENTRAL', N'Kho Trung Tam Vat Tu Y Te', @DeptKhoId, N'Tang ham B1 - Khu A'),
    (N'WH-ER',      N'Kho Truc Cap Cuu',          @DeptCcId,  N'Tang 1 - Phong Truc Cap Cuu'),
    (N'WH-COLD',    N'Kho Bao Quan Lanh',         @DeptKhoId, N'Tang ham B1 - Phong Lanh 2-8C')
) AS src(Code, Name, DepartmentId, LocationDesc)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name, DepartmentId, LocationDesc) VALUES (src.Code, src.Name, src.DepartmentId, src.LocationDesc);

DECLARE @WhCentral INT = (SELECT WarehouseId FROM dbo.Warehouses WHERE Code = N'WH-CENTRAL');
DECLARE @WhCold    INT = (SELECT WarehouseId FROM dbo.Warehouses WHERE Code = N'WH-COLD');

MERGE dbo.StorageLocations AS tgt
USING (VALUES
    (@WhCentral, N'A-01-01', N'Zone A', N'Ke 01', 0),
    (@WhCentral, N'A-01-02', N'Zone A', N'Ke 02', 0),
    (@WhCold,    N'C-01-01', N'Cold',   N'Tu 01', 1)
) AS src(WarehouseId, Code, Zone, Shelf, RequiresColdChain)
ON tgt.WarehouseId = src.WarehouseId AND tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (WarehouseId, Code, Zone, Shelf, RequiresColdChain)
    VALUES (src.WarehouseId, src.Code, src.Zone, src.Shelf, src.RequiresColdChain);
GO

/* 5. Suppliers, Categories & Units of Measure */
MERGE dbo.Suppliers AS tgt
USING (VALUES
    (N'SUP-MEDVN',  N'Cong ty TBYT Viet Nam (Demo)',     N'0301234567', N'Nguyen Van A', N'028-3800-0001', N'sales@medvn-sim.local'),
    (N'SUP-SAIGON', N'Cong ty Vat Tu Sai Gon (Demo)',    N'0307654321', N'Tran Thi B',   N'028-3800-0002', N'orders@sgmed-sim.local'),
    (N'SUP-BIOLAB', N'Cong ty Sinh Pham BioLab (Demo)',  N'0309998887', N'Le Van C',     N'028-3800-0003', N'supply@biolab-sim.local')
) AS src(Code, Name, TaxCode, ContactName, Phone, Email)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name, TaxCode, ContactName, Phone, Email)
    VALUES (src.Code, src.Name, src.TaxCode, src.ContactName, src.Phone, src.Email);

MERGE dbo.ItemCategories AS tgt
USING (VALUES
    (N'CONSUMABLE', N'Vat tu tieu hao y te'),
    (N'INFUSION',   N'Dich truyen & day truyen'),
    (N'PPE',        N'Bao ho ca nhan (PPE)'),
    (N'STERILE',    N'Dung cu vo trung')
) AS src(Code, Name)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name) VALUES (src.Code, src.Name);

MERGE dbo.UnitsOfMeasure AS tgt
USING (VALUES
    (N'CAI', N'Cai'),
    (N'HOP', N'Hop'),
    (N'CHAI', N'Chai'),
    (N'DOI', N'Doi'),
    (N'CUON', N'Cuon')
) AS src(Code, Name)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name) VALUES (src.Code, src.Name);
GO

/* 6. Medical Items */
DECLARE @CatCons INT = (SELECT CategoryId FROM dbo.ItemCategories WHERE Code = N'CONSUMABLE');
DECLARE @CatInf  INT = (SELECT CategoryId FROM dbo.ItemCategories WHERE Code = N'INFUSION');
DECLARE @CatPpe  INT = (SELECT CategoryId FROM dbo.ItemCategories WHERE Code = N'PPE');
DECLARE @UomCai  INT = (SELECT UomId FROM dbo.UnitsOfMeasure WHERE Code = N'CAI');
DECLARE @UomHop  INT = (SELECT UomId FROM dbo.UnitsOfMeasure WHERE Code = N'HOP');
DECLARE @UomChai INT = (SELECT UomId FROM dbo.UnitsOfMeasure WHERE Code = N'CHAI');
DECLARE @UomDoi  INT = (SELECT UomId FROM dbo.UnitsOfMeasure WHERE Code = N'DOI');
DECLARE @UomCuon INT = (SELECT UomId FROM dbo.UnitsOfMeasure WHERE Code = N'CUON');

MERGE dbo.MedicalItems AS tgt
USING (VALUES
    (N'SYR-5ML',    N'Bom tiem vo trung 5ml',           @CatCons, @UomCai,  1, 1, 200.000),
    (N'GLV-STER-M', N'Gang tay phau thuat vo trung M',  @CatPpe,  @UomDoi,  1, 1, 150.000),
    (N'MSK-SURG',   N'Khau trang y te 4 lop',           @CatPpe,  @UomHop,  1, 1, 100.000),
    (N'SAL-500ML',  N'Dung dich NaCl 0.9% 500ml',       @CatInf,  @UomChai, 1, 1, 120.000),
    (N'INF-SET',    N'Day truyen dich vo trung',        @CatInf,  @UomCai,  1, 1, 100.000),
    (N'GAZ-10CM',   N'Gac y te cuon 10cm',              @CatCons, @UomCuon, 1, 1, 80.000)
) AS src(Code, Name, CategoryId, UomId, IsConsumable, RequiresLotTrack, MinStockLevel)
ON tgt.Code = src.Code
WHEN NOT MATCHED THEN
    INSERT (Code, Name, CategoryId, UomId, IsConsumable, RequiresLotTrack, MinStockLevel)
    VALUES (src.Code, src.Name, src.CategoryId, src.UomId, src.IsConsumable, src.RequiresLotTrack, src.MinStockLevel);
GO

/* 7. Initial Lots, Balances & Matching Ledger (so Reconciliation starts at 0 drift) */
IF NOT EXISTS (SELECT 1 FROM dbo.InventoryLots)
BEGIN
    DECLARE @WhC INT = (SELECT WarehouseId FROM dbo.Warehouses WHERE Code = N'WH-CENTRAL');
    DECLARE @Sup1 INT = (SELECT SupplierId FROM dbo.Suppliers WHERE Code = N'SUP-MEDVN');
    DECLARE @Sup2 INT = (SELECT SupplierId FROM dbo.Suppliers WHERE Code = N'SUP-SAIGON');
    DECLARE @AdminId INT = (SELECT UserId FROM dbo.Users WHERE Username = N'hc_admin');
    DECLARE @Today DATE = CONVERT(DATE, SYSUTCDATETIME());

    DECLARE @Syr INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'SYR-5ML');
    DECLARE @Glv INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'GLV-STER-M');
    DECLARE @Msk INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'MSK-SURG');
    DECLARE @Sal INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'SAL-500ML');

    -- Expired lot (must be excluded by FEFO!)
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
    VALUES (@Syr, @Sup1, N'LOT-SYR-EXP-2025', DATEADD(DAY, -30, @Today), N'AVAILABLE');
    DECLARE @LotSyrExp INT = SCOPE_IDENTITY();

    -- Near-expiry eligible lot (FEFO should pick this FIRST!)
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
    VALUES (@Syr, @Sup1, N'LOT-SYR-NEAR-01', DATEADD(DAY, 20, @Today), N'AVAILABLE');
    DECLARE @LotSyrNear INT = SCOPE_IDENTITY();

    -- Later expiry eligible lot (FEFO should pick this SECOND!)
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
    VALUES (@Syr, @Sup2, N'LOT-SYR-LONG-02', DATEADD(DAY, 180, @Today), N'AVAILABLE');
    DECLARE @LotSyrLong INT = SCOPE_IDENTITY();

    -- Gloves (single lot of 100 for concurrency demo)
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
    VALUES (@Glv, @Sup1, N'LOT-GLV-CONC-100', DATEADD(DAY, 150, @Today), N'AVAILABLE');
    DECLARE @LotGlv INT = SCOPE_IDENTITY();

    -- Quarantined lot (must be excluded by FEFO!)
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status, QuarantineReason)
    VALUES (@Msk, @Sup2, N'LOT-MSK-QUAR-01', DATEADD(DAY, 120, @Today), N'QUARANTINE', N'Kiem tra chat luong bao bi');
    DECLARE @LotMskQ INT = SCOPE_IDENTITY();

    -- Valid saline lot
    INSERT INTO dbo.InventoryLots (ItemId, SupplierId, LotNumber, ExpiryDate, Status)
    VALUES (@Sal, @Sup1, N'LOT-SAL-2026-01', DATEADD(DAY, 240, @Today), N'AVAILABLE');
    DECLARE @LotSal INT = SCOPE_IDENTITY();

    INSERT INTO dbo.StockBalances (WarehouseId, ItemId, LotId, QtyOnHand, QtyReserved)
    VALUES
        (@WhC, @Syr, @LotSyrExp,  50, 0),
        (@WhC, @Syr, @LotSyrNear, 40, 0),
        (@WhC, @Syr, @LotSyrLong, 200, 0),
        (@WhC, @Glv, @LotGlv,     100, 0),
        (@WhC, @Msk, @LotMskQ,    60, 0),
        (@WhC, @Sal, @LotSal,     180, 0);

    INSERT INTO dbo.StockTransactions (TransactionNo, TransactionType, WarehouseId, ReferenceType, ReferenceNo, CreatedByUserId, Notes)
    VALUES (N'SEED-OPEN-001', N'RECEIPT', @WhC, N'OPENING_BALANCE', N'SEED-2026', @AdminId, N'So du dau ky mo phong');
    DECLARE @SeedTxId BIGINT = SCOPE_IDENTITY();

    INSERT INTO dbo.StockTransactionDetails (TransactionId, ItemId, LotId, QuantityDelta, BalanceAfter, UnitPrice)
    VALUES
        (@SeedTxId, @Syr, @LotSyrExp,  50,  50, 2500),
        (@SeedTxId, @Syr, @LotSyrNear, 40,  40, 2500),
        (@SeedTxId, @Syr, @LotSyrLong, 200, 200, 2400),
        (@SeedTxId, @Glv, @LotGlv,     100, 100, 12000),
        (@SeedTxId, @Msk, @LotMskQ,    60,  60, 45000),
        (@SeedTxId, @Sal, @LotSal,     180, 180, 15000);
END
GO

/* 8. Sample Open Purchase Order */
IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PoNumber = N'PO-HC-2026-001')
BEGIN
    DECLARE @Sup INT = (SELECT SupplierId FROM dbo.Suppliers WHERE Code = N'SUP-MEDVN');
    DECLARE @Wh  INT = (SELECT WarehouseId FROM dbo.Warehouses WHERE Code = N'WH-CENTRAL');
    DECLARE @ProcUser INT = (SELECT UserId FROM dbo.Users WHERE Username = N'hc_procurement');
    DECLARE @SyrItem INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'SYR-5ML');
    DECLARE @SalItem INT = (SELECT ItemId FROM dbo.MedicalItems WHERE Code = N'SAL-500ML');

    INSERT INTO dbo.PurchaseOrders (PoNumber, SupplierId, WarehouseId, Status, ExpectedDate, CreatedByUserId, Notes)
    VALUES (N'PO-HC-2026-001', @Sup, @Wh, N'OPEN', DATEADD(DAY, 7, CONVERT(DATE, SYSUTCDATETIME())), @ProcUser, N'Don dat hang bo sung dinh ky');
    DECLARE @PoId INT = SCOPE_IDENTITY();

    INSERT INTO dbo.PurchaseOrderDetails (PurchaseOrderId, ItemId, OrderedQty, ReceivedQty, UnitPrice)
    VALUES
        (@PoId, @SyrItem, 500, 0, 2450),
        (@PoId, @SalItem, 200, 0, 14800);
END
GO

PRINT 'Seed data for MiniERP_Healthcare applied successfully.';
GO
