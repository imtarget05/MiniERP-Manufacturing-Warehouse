# SQL Server 2022 Healthcare Inventory ERD

> Phản ánh chính xác 23 bảng trong `sql/sqlserver/01_schema.sql`. Dữ liệu mô phỏng (synthetic), không chứa dữ liệu bệnh nhân thực.

```mermaid
erDiagram
    Departments ||--o{ Users : assigns
    Departments ||--o{ Warehouses : owns
    Departments ||--o{ DepartmentRequests : submits
    Departments ||--o{ StockTransactions : receives
    Users ||--o{ UserRoles : has
    Roles ||--o{ UserRoles : grants

    Warehouses ||--o{ StorageLocations : contains
    Warehouses ||--o{ StockBalances : holds
    Warehouses ||--o{ StockTransactions : executes
    Suppliers ||--o{ PurchaseOrders : fulfills
    Suppliers ||--o{ InventoryLots : supplies

    ItemCategories ||--o{ MedicalItems : classifies
    UnitsOfMeasure ||--o{ MedicalItems : measures
    MedicalItems ||--o{ PurchaseOrderDetails : ordered_in
    MedicalItems ||--o{ InventoryLots : tracked_by
    MedicalItems ||--o{ StockBalances : balanced_in
    MedicalItems ||--o{ StockTransactionDetails : moved_in

    PurchaseOrders ||--o{ PurchaseOrderDetails : includes
    InventoryLots ||--o{ StockBalances : stored_as
    InventoryLots ||--o{ StockTransactionDetails : audited_in
    StockTransactions ||--o{ StockTransactionDetails : details

    DepartmentRequests ||--o{ DepartmentRequestDetails : lines
    MedicalItems ||--o{ DepartmentRequestDetails : requested
    Users ||--o{ Approvals : requests_or_decides
    Users ||--o{ StockAdjustments : requests_or_approves
    MedicalItems ||--o{ StockAdjustments : adjusted
    InventoryLots ||--o{ StockAdjustments : counted
    Users ||--o{ Notifications : receives
    Users ||--o{ IdempotencyRecords : submits
```

## Health Tracker `.NET 8 + EF Core` ERD (`services/healthcare-dotnet-api/`)

```mermaid
erDiagram
    Departments ||--o{ Doctors : employs
    Doctors ||--o{ Appointments : conducts
    PatientProfiles ||--o{ Appointments : books
    PatientProfiles ||--o{ HealthMeasurements : records
    PatientProfiles ||--o{ NotificationEvents : notified
```

- **Unique Filtered Index**: `UX_Appointments_Doctor_Slot_Active` on `(DoctorId, SlotStartUtc) WHERE [Status] <> N'CANCELLED'` — chống đặt trùng lịch ngay ở mức SQL Server 2022, đồng thời cho phép đặt lại khung giờ sau khi hủy.
- **Optimistic Concurrency**: `Appointment.RowVer` (`ROWVERSION`) — bắt xung đột `DbUpdateConcurrencyException` khi vừa hủy vừa đổi lịch đồng thời.
