/* ============================================================================
 * MiniERP Healthcare Inventory Module - SQL Server 2022 Schema
 * Target DB: MiniERP_Healthcare (disposable dev/test database)
 * Note: Portfolio simulation with synthetic data only. No real patient data.
 * Oracle schema in /sql/01_schema.sql is preserved unchanged.
 * ============================================================================ */

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_ID(N'MiniERP_Healthcare') IS NULL
BEGIN
    CREATE DATABASE [MiniERP_Healthcare];
END
GO

USE [MiniERP_Healthcare];
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
 * 1. Security & Organization Master Tables
 * ============================================================================ */
IF OBJECT_ID(N'dbo.Departments', N'U') IS NULL
CREATE TABLE dbo.Departments (
    DepartmentId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Departments PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(30)  NOT NULL CONSTRAINT UQ_Departments_Code UNIQUE,
    Name            NVARCHAR(150) NOT NULL,
    IsActive        BIT           NOT NULL CONSTRAINT DF_Departments_IsActive DEFAULT (1),
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_Departments_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.Users', N'U') IS NULL
CREATE TABLE dbo.Users (
    UserId          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Users PRIMARY KEY CLUSTERED,
    Username        NVARCHAR(50)  NOT NULL CONSTRAINT UQ_Users_Username UNIQUE,
    PasswordHash    NVARCHAR(256) NOT NULL,
    FullName        NVARCHAR(120) NOT NULL,
    Email           NVARCHAR(150) NULL,
    DepartmentId    INT           NULL CONSTRAINT FK_Users_Departments FOREIGN KEY REFERENCES dbo.Departments(DepartmentId),
    IsActive        BIT           NOT NULL CONSTRAINT DF_Users_IsActive DEFAULT (1),
    LastLoginAt     DATETIME2(3)  NULL,
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_Users_CreatedAt DEFAULT (SYSUTCDATETIME()),
    RowVer          ROWVERSION    NOT NULL
);
GO

IF OBJECT_ID(N'dbo.Roles', N'U') IS NULL
CREATE TABLE dbo.Roles (
    RoleId          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Roles PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(40)  NOT NULL CONSTRAINT UQ_Roles_Code UNIQUE,
    Name            NVARCHAR(100) NOT NULL,
    Description     NVARCHAR(250) NULL
);
GO

IF OBJECT_ID(N'dbo.UserRoles', N'U') IS NULL
CREATE TABLE dbo.UserRoles (
    UserId          INT NOT NULL CONSTRAINT FK_UserRoles_Users FOREIGN KEY REFERENCES dbo.Users(UserId),
    RoleId          INT NOT NULL CONSTRAINT FK_UserRoles_Roles FOREIGN KEY REFERENCES dbo.Roles(RoleId),
    AssignedAt      DATETIME2(3) NOT NULL CONSTRAINT DF_UserRoles_AssignedAt DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_UserRoles PRIMARY KEY CLUSTERED (UserId, RoleId)
);
GO

/* ============================================================================
 * 2. Warehouse, Suppliers & Medical Item Catalog
 * ============================================================================ */
IF OBJECT_ID(N'dbo.Warehouses', N'U') IS NULL
CREATE TABLE dbo.Warehouses (
    WarehouseId     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Warehouses PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(30)  NOT NULL CONSTRAINT UQ_Warehouses_Code UNIQUE,
    Name            NVARCHAR(150) NOT NULL,
    DepartmentId    INT           NULL CONSTRAINT FK_Warehouses_Departments FOREIGN KEY REFERENCES dbo.Departments(DepartmentId),
    LocationDesc    NVARCHAR(200) NULL,
    IsActive        BIT           NOT NULL CONSTRAINT DF_Warehouses_IsActive DEFAULT (1),
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_Warehouses_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.StorageLocations', N'U') IS NULL
CREATE TABLE dbo.StorageLocations (
    StorageLocationId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StorageLocations PRIMARY KEY CLUSTERED,
    WarehouseId       INT           NOT NULL CONSTRAINT FK_StorageLocations_Warehouses FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    Code              NVARCHAR(40)  NOT NULL,
    Zone              NVARCHAR(40)  NULL,
    Shelf             NVARCHAR(40)  NULL,
    RequiresColdChain BIT           NOT NULL CONSTRAINT DF_StorageLocations_ColdChain DEFAULT (0),
    IsActive          BIT           NOT NULL CONSTRAINT DF_StorageLocations_IsActive DEFAULT (1),
    CONSTRAINT UQ_StorageLocations_WhCode UNIQUE (WarehouseId, Code)
);
GO

IF OBJECT_ID(N'dbo.Suppliers', N'U') IS NULL
CREATE TABLE dbo.Suppliers (
    SupplierId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Suppliers PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(30)  NOT NULL CONSTRAINT UQ_Suppliers_Code UNIQUE,
    Name            NVARCHAR(200) NOT NULL,
    TaxCode         NVARCHAR(40)  NULL,
    ContactName     NVARCHAR(120) NULL,
    Phone           NVARCHAR(30)  NULL,
    Email           NVARCHAR(150) NULL,
    IsActive        BIT           NOT NULL CONSTRAINT DF_Suppliers_IsActive DEFAULT (1),
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_Suppliers_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.ItemCategories', N'U') IS NULL
CREATE TABLE dbo.ItemCategories (
    CategoryId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ItemCategories PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(30)  NOT NULL CONSTRAINT UQ_ItemCategories_Code UNIQUE,
    Name            NVARCHAR(120) NOT NULL
);
GO

IF OBJECT_ID(N'dbo.UnitsOfMeasure', N'U') IS NULL
CREATE TABLE dbo.UnitsOfMeasure (
    UomId           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_UnitsOfMeasure PRIMARY KEY CLUSTERED,
    Code            NVARCHAR(20)  NOT NULL CONSTRAINT UQ_UnitsOfMeasure_Code UNIQUE,
    Name            NVARCHAR(60)  NOT NULL
);
GO

IF OBJECT_ID(N'dbo.MedicalItems', N'U') IS NULL
CREATE TABLE dbo.MedicalItems (
    ItemId            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_MedicalItems PRIMARY KEY CLUSTERED,
    Code              NVARCHAR(40)   NOT NULL CONSTRAINT UQ_MedicalItems_Code UNIQUE,
    Name              NVARCHAR(200)  NOT NULL,
    CategoryId        INT            NOT NULL CONSTRAINT FK_MedicalItems_Categories FOREIGN KEY REFERENCES dbo.ItemCategories(CategoryId),
    UomId             INT            NOT NULL CONSTRAINT FK_MedicalItems_Uom FOREIGN KEY REFERENCES dbo.UnitsOfMeasure(UomId),
    IsConsumable      BIT            NOT NULL CONSTRAINT DF_MedicalItems_IsConsumable DEFAULT (1),
    RequiresLotTrack  BIT            NOT NULL CONSTRAINT DF_MedicalItems_RequiresLot DEFAULT (1),
    MinStockLevel     DECIMAL(18,3)  NOT NULL CONSTRAINT DF_MedicalItems_MinStock DEFAULT (0)
                      CONSTRAINT CK_MedicalItems_MinStock CHECK (MinStockLevel >= 0),
    IsActive          BIT            NOT NULL CONSTRAINT DF_MedicalItems_IsActive DEFAULT (1),
    CreatedAt         DATETIME2(3)   NOT NULL CONSTRAINT DF_MedicalItems_CreatedAt DEFAULT (SYSUTCDATETIME()),
    RowVer            ROWVERSION     NOT NULL
);
GO

/* ============================================================================
 * 3. Purchase Orders
 * ============================================================================ */
IF OBJECT_ID(N'dbo.PurchaseOrders', N'U') IS NULL
CREATE TABLE dbo.PurchaseOrders (
    PurchaseOrderId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseOrders PRIMARY KEY CLUSTERED,
    PoNumber        NVARCHAR(40)  NOT NULL CONSTRAINT UQ_PurchaseOrders_PoNumber UNIQUE,
    SupplierId      INT           NOT NULL CONSTRAINT FK_PurchaseOrders_Suppliers FOREIGN KEY REFERENCES dbo.Suppliers(SupplierId),
    WarehouseId     INT           NOT NULL CONSTRAINT FK_PurchaseOrders_Warehouses FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    Status          NVARCHAR(30)  NOT NULL CONSTRAINT DF_PurchaseOrders_Status DEFAULT (N'OPEN')
                    CONSTRAINT CK_PurchaseOrders_Status CHECK (Status IN (N'DRAFT', N'OPEN', N'PARTIALLY_RECEIVED', N'COMPLETED', N'CANCELLED')),
    OrderDate       DATE          NOT NULL CONSTRAINT DF_PurchaseOrders_OrderDate DEFAULT (CONVERT(DATE, SYSUTCDATETIME())),
    ExpectedDate    DATE          NULL,
    CreatedByUserId INT           NOT NULL CONSTRAINT FK_PurchaseOrders_CreatedBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    Notes           NVARCHAR(500) NULL,
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_PurchaseOrders_CreatedAt DEFAULT (SYSUTCDATETIME()),
    RowVer          ROWVERSION    NOT NULL
);
GO

IF OBJECT_ID(N'dbo.PurchaseOrderDetails', N'U') IS NULL
CREATE TABLE dbo.PurchaseOrderDetails (
    PoDetailId       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseOrderDetails PRIMARY KEY CLUSTERED,
    PurchaseOrderId  INT           NOT NULL CONSTRAINT FK_PoDetails_Po FOREIGN KEY REFERENCES dbo.PurchaseOrders(PurchaseOrderId),
    ItemId           INT           NOT NULL CONSTRAINT FK_PoDetails_Item FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    OrderedQty       DECIMAL(18,3) NOT NULL CONSTRAINT CK_PoDetails_OrderedQty CHECK (OrderedQty > 0),
    ReceivedQty      DECIMAL(18,3) NOT NULL CONSTRAINT DF_PoDetails_ReceivedQty DEFAULT (0)
                     CONSTRAINT CK_PoDetails_ReceivedQty CHECK (ReceivedQty >= 0),
    UnitPrice        DECIMAL(18,2) NOT NULL CONSTRAINT DF_PoDetails_UnitPrice DEFAULT (0)
                     CONSTRAINT CK_PoDetails_UnitPrice CHECK (UnitPrice >= 0),
    CONSTRAINT UQ_PoDetails_PoItem UNIQUE (PurchaseOrderId, ItemId)
);
GO

/* ============================================================================
 * 4. Inventory Lots, Stock Balances & Immutable Stock Ledger
 * ============================================================================ */
IF OBJECT_ID(N'dbo.InventoryLots', N'U') IS NULL
CREATE TABLE dbo.InventoryLots (
    LotId             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_InventoryLots PRIMARY KEY CLUSTERED,
    ItemId            INT           NOT NULL CONSTRAINT FK_InventoryLots_Items FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    SupplierId        INT           NULL CONSTRAINT FK_InventoryLots_Suppliers FOREIGN KEY REFERENCES dbo.Suppliers(SupplierId),
    LotNumber         NVARCHAR(60)  NOT NULL,
    ManufactureDate   DATE          NULL,
    ExpiryDate        DATE          NOT NULL,
    Status            NVARCHAR(20)  NOT NULL CONSTRAINT DF_InventoryLots_Status DEFAULT (N'AVAILABLE')
                      CONSTRAINT CK_InventoryLots_Status CHECK (Status IN (N'AVAILABLE', N'QUARANTINE', N'RECALLED', N'EXPIRED', N'DEPLETED')),
    QuarantineReason  NVARCHAR(300) NULL,
    ReceivedAt        DATETIME2(3)  NOT NULL CONSTRAINT DF_InventoryLots_ReceivedAt DEFAULT (SYSUTCDATETIME()),
    RowVer            ROWVERSION    NOT NULL,
    CONSTRAINT UQ_InventoryLots_ItemLot UNIQUE (ItemId, LotNumber)
);
GO

IF OBJECT_ID(N'dbo.StockBalances', N'U') IS NULL
CREATE TABLE dbo.StockBalances (
    StockBalanceId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockBalances PRIMARY KEY CLUSTERED,
    WarehouseId       INT           NOT NULL CONSTRAINT FK_StockBalances_Warehouses FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    StorageLocationId INT           NULL CONSTRAINT FK_StockBalances_Locations FOREIGN KEY REFERENCES dbo.StorageLocations(StorageLocationId),
    ItemId            INT           NOT NULL CONSTRAINT FK_StockBalances_Items FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    LotId             INT           NOT NULL CONSTRAINT FK_StockBalances_Lots FOREIGN KEY REFERENCES dbo.InventoryLots(LotId),
    QtyOnHand         DECIMAL(18,3) NOT NULL CONSTRAINT DF_StockBalances_QtyOnHand DEFAULT (0)
                      CONSTRAINT CK_StockBalances_QtyOnHand CHECK (QtyOnHand >= 0),
    QtyReserved       DECIMAL(18,3) NOT NULL CONSTRAINT DF_StockBalances_QtyReserved DEFAULT (0)
                      CONSTRAINT CK_StockBalances_QtyReserved CHECK (QtyReserved >= 0),
    UpdatedAt         DATETIME2(3)  NOT NULL CONSTRAINT DF_StockBalances_UpdatedAt DEFAULT (SYSUTCDATETIME()),
    RowVer            ROWVERSION    NOT NULL,
    CONSTRAINT UQ_StockBalances_WhItemLot UNIQUE (WarehouseId, ItemId, LotId),
    CONSTRAINT CK_StockBalances_ReservedLeOnHand CHECK (QtyReserved <= QtyOnHand)
);
GO

IF OBJECT_ID(N'dbo.StockTransactions', N'U') IS NULL
CREATE TABLE dbo.StockTransactions (
    TransactionId    BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockTransactions PRIMARY KEY CLUSTERED,
    TransactionNo    NVARCHAR(40)  NOT NULL CONSTRAINT UQ_StockTransactions_No UNIQUE,
    TransactionType  NVARCHAR(30)  NOT NULL
                     CONSTRAINT CK_StockTransactions_Type CHECK (TransactionType IN (N'RECEIPT', N'ISSUE', N'TRANSFER_OUT', N'TRANSFER_IN', N'ADJUSTMENT', N'RECONCILIATION', N'DISPOSAL')),
    WarehouseId      INT           NOT NULL CONSTRAINT FK_StockTransactions_Wh FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    TargetWarehouseId INT          NULL CONSTRAINT FK_StockTransactions_TargetWh FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    DepartmentId     INT           NULL CONSTRAINT FK_StockTransactions_Dept FOREIGN KEY REFERENCES dbo.Departments(DepartmentId),
    ReferenceType    NVARCHAR(40)  NULL,
    ReferenceNo      NVARCHAR(60)  NULL,
    IdempotencyKey   NVARCHAR(100) NULL,
    CreatedByUserId  INT           NOT NULL CONSTRAINT FK_StockTransactions_User FOREIGN KEY REFERENCES dbo.Users(UserId),
    Notes            NVARCHAR(500) NULL,
    CreatedAt        DATETIME2(3)  NOT NULL CONSTRAINT DF_StockTransactions_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.StockTransactionDetails', N'U') IS NULL
CREATE TABLE dbo.StockTransactionDetails (
    TransactionDetailId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockTransactionDetails PRIMARY KEY CLUSTERED,
    TransactionId       BIGINT        NOT NULL CONSTRAINT FK_StockTxDetails_Tx FOREIGN KEY REFERENCES dbo.StockTransactions(TransactionId),
    ItemId              INT           NOT NULL CONSTRAINT FK_StockTxDetails_Item FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    LotId               INT           NOT NULL CONSTRAINT FK_StockTxDetails_Lot FOREIGN KEY REFERENCES dbo.InventoryLots(LotId),
    QuantityDelta       DECIMAL(18,3) NOT NULL CONSTRAINT CK_StockTxDetails_NonZero CHECK (QuantityDelta <> 0),
    BalanceAfter        DECIMAL(18,3) NULL,
    UnitPrice           DECIMAL(18,2) NULL
);
GO

/* ============================================================================
 * 5. Department Supply Requests, Approvals & Stock Adjustments
 * ============================================================================ */
IF OBJECT_ID(N'dbo.DepartmentRequests', N'U') IS NULL
CREATE TABLE dbo.DepartmentRequests (
    RequestId        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DepartmentRequests PRIMARY KEY CLUSTERED,
    RequestNo        NVARCHAR(40)  NOT NULL CONSTRAINT UQ_DepartmentRequests_No UNIQUE,
    DepartmentId     INT           NOT NULL CONSTRAINT FK_DeptRequests_Dept FOREIGN KEY REFERENCES dbo.Departments(DepartmentId),
    WarehouseId      INT           NOT NULL CONSTRAINT FK_DeptRequests_Wh FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    Status           NVARCHAR(30)  NOT NULL CONSTRAINT DF_DeptRequests_Status DEFAULT (N'DRAFT')
                     CONSTRAINT CK_DeptRequests_Status CHECK (Status IN (N'DRAFT', N'SUBMITTED', N'APPROVED', N'REJECTED', N'PARTIALLY_FULFILLED', N'FULFILLED', N'CANCELLED')),
    RequestedByUserId INT          NOT NULL CONSTRAINT FK_DeptRequests_ReqBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    ApprovedByUserId  INT          NULL CONSTRAINT FK_DeptRequests_AppBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    NeededByDate     DATE          NULL,
    Notes            NVARCHAR(500) NULL,
    CreatedAt        DATETIME2(3)  NOT NULL CONSTRAINT DF_DeptRequests_CreatedAt DEFAULT (SYSUTCDATETIME()),
    UpdatedAt        DATETIME2(3)  NOT NULL CONSTRAINT DF_DeptRequests_UpdatedAt DEFAULT (SYSUTCDATETIME()),
    RowVer           ROWVERSION    NOT NULL
);
GO

IF OBJECT_ID(N'dbo.DepartmentRequestDetails', N'U') IS NULL
CREATE TABLE dbo.DepartmentRequestDetails (
    RequestDetailId  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DepartmentRequestDetails PRIMARY KEY CLUSTERED,
    RequestId        INT           NOT NULL CONSTRAINT FK_DeptReqDetails_Req FOREIGN KEY REFERENCES dbo.DepartmentRequests(RequestId),
    ItemId           INT           NOT NULL CONSTRAINT FK_DeptReqDetails_Item FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    RequestedQty     DECIMAL(18,3) NOT NULL CONSTRAINT CK_DeptReqDetails_ReqQty CHECK (RequestedQty > 0),
    IssuedQty        DECIMAL(18,3) NOT NULL CONSTRAINT DF_DeptReqDetails_IssuedQty DEFAULT (0)
                     CONSTRAINT CK_DeptReqDetails_IssuedQty CHECK (IssuedQty >= 0),
    CONSTRAINT UQ_DeptReqDetails_ReqItem UNIQUE (RequestId, ItemId)
);
GO

IF OBJECT_ID(N'dbo.Approvals', N'U') IS NULL
CREATE TABLE dbo.Approvals (
    ApprovalId       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Approvals PRIMARY KEY CLUSTERED,
    EntityType       NVARCHAR(40)  NOT NULL,
    EntityId         INT           NOT NULL,
    RequestedByUserId INT          NOT NULL CONSTRAINT FK_Approvals_ReqBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    DecidedByUserId   INT          NULL CONSTRAINT FK_Approvals_DecBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    Status           NVARCHAR(20)  NOT NULL CONSTRAINT DF_Approvals_Status DEFAULT (N'PENDING')
                     CONSTRAINT CK_Approvals_Status CHECK (Status IN (N'PENDING', N'APPROVED', N'REJECTED')),
    DecisionNotes    NVARCHAR(500) NULL,
    RequestedAt      DATETIME2(3)  NOT NULL CONSTRAINT DF_Approvals_ReqAt DEFAULT (SYSUTCDATETIME()),
    DecidedAt        DATETIME2(3)  NULL,
    CONSTRAINT CK_Approvals_NoSelfApprove CHECK (DecidedByUserId IS NULL OR DecidedByUserId <> RequestedByUserId)
);
GO

IF OBJECT_ID(N'dbo.StockAdjustments', N'U') IS NULL
CREATE TABLE dbo.StockAdjustments (
    AdjustmentId     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StockAdjustments PRIMARY KEY CLUSTERED,
    AdjustmentNo     NVARCHAR(40)  NOT NULL CONSTRAINT UQ_StockAdjustments_No UNIQUE,
    WarehouseId      INT           NOT NULL CONSTRAINT FK_StockAdj_Wh FOREIGN KEY REFERENCES dbo.Warehouses(WarehouseId),
    ItemId           INT           NOT NULL CONSTRAINT FK_StockAdj_Item FOREIGN KEY REFERENCES dbo.MedicalItems(ItemId),
    LotId            INT           NOT NULL CONSTRAINT FK_StockAdj_Lot FOREIGN KEY REFERENCES dbo.InventoryLots(LotId),
    SystemQty        DECIMAL(18,3) NOT NULL,
    CountedQty       DECIMAL(18,3) NOT NULL CONSTRAINT CK_StockAdj_CountedQty CHECK (CountedQty >= 0),
    VarianceQty      AS (CountedQty - SystemQty) PERSISTED,
    Reason           NVARCHAR(300) NOT NULL,
    Status           NVARCHAR(20)  NOT NULL CONSTRAINT DF_StockAdj_Status DEFAULT (N'PENDING')
                     CONSTRAINT CK_StockAdj_Status CHECK (Status IN (N'PENDING', N'APPROVED', N'REJECTED', N'POSTED')),
    RequestedByUserId INT          NOT NULL CONSTRAINT FK_StockAdj_ReqBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    ApprovedByUserId  INT          NULL CONSTRAINT FK_StockAdj_AppBy FOREIGN KEY REFERENCES dbo.Users(UserId),
    CreatedAt        DATETIME2(3)  NOT NULL CONSTRAINT DF_StockAdj_CreatedAt DEFAULT (SYSUTCDATETIME()),
    DecidedAt        DATETIME2(3)  NULL,
    RowVer           ROWVERSION    NOT NULL
);
GO

/* ============================================================================
 * 6. Audit Logs, Notifications & Idempotency Records
 * ============================================================================ */
IF OBJECT_ID(N'dbo.AuditLogs', N'U') IS NULL
CREATE TABLE dbo.AuditLogs (
    AuditLogId      BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AuditLogs PRIMARY KEY CLUSTERED,
    EventType       NVARCHAR(60)  NOT NULL,
    EntityType      NVARCHAR(50)  NOT NULL,
    EntityKey       NVARCHAR(80)  NULL,
    ActorUsername   NVARCHAR(60)  NOT NULL,
    CorrelationId   NVARCHAR(64)  NULL,
    DetailsJson     NVARCHAR(MAX) NULL,
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_AuditLogs_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.Notifications', N'U') IS NULL
CREATE TABLE dbo.Notifications (
    NotificationId  BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Notifications PRIMARY KEY CLUSTERED,
    EventType       NVARCHAR(50)  NOT NULL,
    Severity        NVARCHAR(20)  NOT NULL CONSTRAINT DF_Notifications_Severity DEFAULT (N'INFO')
                    CONSTRAINT CK_Notifications_Severity CHECK (Severity IN (N'INFO', N'WARNING', N'CRITICAL')),
    RecipientUserId INT           NULL CONSTRAINT FK_Notifications_Users FOREIGN KEY REFERENCES dbo.Users(UserId),
    DepartmentId    INT           NULL CONSTRAINT FK_Notifications_Depts FOREIGN KEY REFERENCES dbo.Departments(DepartmentId),
    Title           NVARCHAR(160) NOT NULL,
    Message         NVARCHAR(600) NOT NULL,
    IsRead          BIT           NOT NULL CONSTRAINT DF_Notifications_IsRead DEFAULT (0),
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_Notifications_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'dbo.IdempotencyRecords', N'U') IS NULL
CREATE TABLE dbo.IdempotencyRecords (
    IdempotencyId   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_IdempotencyRecords PRIMARY KEY CLUSTERED,
    IdempotencyKey  NVARCHAR(100) NOT NULL CONSTRAINT UQ_IdempotencyRecords_Key UNIQUE,
    Operation       NVARCHAR(60)  NOT NULL,
    RequestHash     NVARCHAR(64)  NOT NULL,
    StatusCode      INT           NOT NULL,
    ResponseJson    NVARCHAR(MAX) NULL,
    CreatedByUserId INT           NULL CONSTRAINT FK_IdempotencyRecords_Users FOREIGN KEY REFERENCES dbo.Users(UserId),
    CreatedAt       DATETIME2(3)  NOT NULL CONSTRAINT DF_IdempotencyRecords_CreatedAt DEFAULT (SYSUTCDATETIME())
);
GO

/* ============================================================================
 * 7. Nonclustered Performance Indexes
 * ============================================================================ */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_InventoryLots_FEFO' AND object_id = OBJECT_ID(N'dbo.InventoryLots'))
    CREATE NONCLUSTERED INDEX IX_InventoryLots_FEFO
    ON dbo.InventoryLots (ItemId, Status, ExpiryDate ASC, ReceivedAt ASC)
    INCLUDE (LotNumber, SupplierId);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockBalances_Item_Wh' AND object_id = OBJECT_ID(N'dbo.StockBalances'))
    CREATE NONCLUSTERED INDEX IX_StockBalances_Item_Wh
    ON dbo.StockBalances (ItemId, WarehouseId)
    INCLUDE (LotId, QtyOnHand, QtyReserved);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockTransactions_CreatedAt_Type' AND object_id = OBJECT_ID(N'dbo.StockTransactions'))
    CREATE NONCLUSTERED INDEX IX_StockTransactions_CreatedAt_Type
    ON dbo.StockTransactions (CreatedAt DESC, TransactionType)
    INCLUDE (TransactionNo, WarehouseId, DepartmentId, ReferenceNo);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockTxDetails_Tx_Item_Lot' AND object_id = OBJECT_ID(N'dbo.StockTransactionDetails'))
    CREATE NONCLUSTERED INDEX IX_StockTxDetails_Tx_Item_Lot
    ON dbo.StockTransactionDetails (ItemId, LotId)
    INCLUDE (TransactionId, QuantityDelta);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_AuditLogs_CreatedAt_Event' AND object_id = OBJECT_ID(N'dbo.AuditLogs'))
    CREATE NONCLUSTERED INDEX IX_AuditLogs_CreatedAt_Event
    ON dbo.AuditLogs (CreatedAt DESC, EventType)
    INCLUDE (EntityType, EntityKey, ActorUsername);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockTransactions_Idempotency' AND object_id = OBJECT_ID(N'dbo.StockTransactions'))
    CREATE UNIQUE NONCLUSTERED INDEX IX_StockTransactions_Idempotency
    ON dbo.StockTransactions (IdempotencyKey)
    WHERE IdempotencyKey IS NOT NULL;
GO

PRINT 'Schema MiniERP_Healthcare created/verified successfully.';
GO
