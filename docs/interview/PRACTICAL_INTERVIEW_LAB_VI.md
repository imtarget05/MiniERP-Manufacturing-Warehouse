# Sổ tay Phỏng vấn Thực chiến & Bài tập (C# · ASP.NET Core · SQL Server 2022)

Mọi câu hỏi và bài tập dưới đây đều gắn trực tiếp với mã nguồn thật trong hai repo:
- `MiniERP-Manufacturing-Warehouse` (`feature/healthcare-sqlserver`)
- `Health-Tracker-App-v1.2` (`feature/dotnet-healthcare-api`)

## Phần A — Trọng tâm C# & ASP.NET Core (Câu hỏi cốt lõi)
1. **Minimal API vs Controller Web API?** — MiniERP dùng Minimal API (`src/Healthcare/HealthcareEndpoints.cs`) gọn nhẹ, ít boilerplate; dự án lớn phức tạp có thể nhóm theo `MapGroup` hoặc Controller.
2. **DI Lifetimes (`Singleton`, `Scoped`, `Transient`)?** — `HealthcareSqlServerService` đăng ký `Singleton` trong `Program.cs` vì chỉ giữ connection string và logger, mỗi query mở/đóng `SqlConnection` riêng trong `await using`. `HealthcareDbContext` (EF Core) đăng ký `Scoped` (mặc định của `AddDbContext`) vì `DbContext` không thread-safe.
3. **Middleware pipeline & thứ tự?** — `CorrelationIdMiddleware` chạy sớm để gắn `X-Correlation-ID` cho toàn bộ request/log/audit. `UseAuthentication()` phải đứng trước `AuditMiddleware` và `UseAuthorization()`.
4. **Authentication vs Authorization?** — `MiniErpBearerHandler` (`TokenService.cs`) xác thực token HS256 (401 nếu thiếu/hết hạn); `HasAnyRole(...)` trong `HealthcareEndpoints.cs` phân quyền theo vai trò (403 nếu sai quyền).
5. **PBKDF2 password hashing?** — `PasswordHashService.cs` dùng SHA-256, 210,000 iterations, salt ngẫu nhiên 16 bytes, so sánh bằng `CryptographicOperations.FixedTimeEquals` để chống timing attack.
6. **Tại sao dùng `await using var conn = new SqlConnection(...)`?** — Giải phóng connection về connection pool ngay khi xong, tránh cạn pool (`connection pool exhaustion`).

## Phần B — Trọng tâm SQL Server 2022, T-SQL, Dapper & EF Core
7. **Dapper vs EF Core?** — MiniERP dùng Dapper + T-SQL stored procedures để kiểm soát chặt locking (`UPDLOCK, HOLDLOCK`), FEFO cursor và execution plan. Health Tracker dùng EF Core + LINQ cho CRUD chuẩn, migrations/schema rõ ràng và `RowVersion` optimistic concurrency.
8. **Clustered vs Nonclustered Index?** — Mọi bảng trong `01_schema.sql` có `PRIMARY KEY CLUSTERED`. `IX_InventoryLots_FEFO` là nonclustered covering index (`INCLUDE (LotNumber, SupplierId)`) giúp `usp_IssueStockFefo` tìm lô nhanh bằng **Index Seek** (2 logical reads).
9. **Tại sao `sqlcmd` báo lỗi `Msg 1934` với `PERSISTED` computed column và filtered index?** — `sqlcmd` mặc định `QUOTED_IDENTIFIER OFF`; SSMS mặc định `ON`. Sửa dứt điểm bằng `SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;` ngay đầu `01_schema.sql` và `03_seed.sql`.
10. **Optimistic vs Pessimistic Concurrency?** —
    - *Pessimistic*: `usp_IssueStockFefo` dùng `WITH (UPDLOCK, HOLDLOCK)` khóa dòng tồn kho trong transaction để 2 nhân viên không thể cùng xuất 80 từ 100.
    - *Optimistic*: `Appointment.RowVer` (`ROWVERSION`) trong Health Tracker không giữ lock lâu, phát hiện xung đột khi `SaveChangesAsync()` ném `DbUpdateConcurrencyException`.
11. **Filtered Unique Index giải quyết bài toán đặt lịch thế nào?** — `UX_Appointments_Doctor_Slot_Active` trên `(DoctorId, SlotStartUtc) WHERE [Status] <> N'CANCELLED'` ngăn đặt trùng khi 2 request đến cùng lúc, nhưng khi lịch cũ chuyển `CANCELLED` thì khung giờ lại được mở.
12. **Idempotency ngăn duplicate submission thế nào?** — `dbo.IdempotencyRecords` có ràng buộc `UNIQUE(IdempotencyKey)`. Khi client retry do timeout mạng, lần 2 bị chặn ngay với lỗi `50014 -> HTTP 409 ERR_DUPLICATE_REPLAY`.
13. **Phòng tránh Deadlock?** — `usp_TransferStock` luôn khóa theo thứ tự `WarehouseId` tăng dần; `usp_IssueStockFefo` duyệt lô theo thứ tự xác định `(ExpiryDate, ReceivedAt, LotId)`.
14. **Xử lý SQL Injection?** — Tất cả query trong `HealthcareSqlServerService.cs` đều dùng Dapper `@Parameter`, tuyệt đối không nối chuỗi SQL. Đã kiểm chứng với payload `' OR 1=1; DROP TABLE dbo.MedicalItems;--`.
15. **Đối chiếu số dư & sổ cái (Reconciliation)?** — `dbo.vw_InventoryReconciliation` dùng CTE tính `SUM(QuantityDelta)` từ `StockTransactionDetails` rồi `LEFT JOIN` với `StockBalances.QtyOnHand` để phát hiện `DiscrepancyQty <> 0`.

## Phần C — 10 Bài tập thực chiến cốt lõi (tóm tắt vấn đề → giải pháp → test)
| # | Tình huống | Nguyên nhân / Rủi ro | Giải pháp đã triển khai | Test / Minh chứng |
|---|---|---|---|---|
| 1 | 2 NV cùng xuất 80 từ 100 | Race condition → âm kho | `UPDLOCK, HOLDLOCK` + `CHECK (QtyOnHand >= 0)` | `Scenario01_ConcurrentIssue...` (PASS) |
| 2 | Retry do timeout mạng | Double stock receipt | `IdempotencyRecords` UNIQUE key | `Scenario02_DuplicateGoodsReceipt...` (PASS) |
| 3 | Lỗi ghi ledger giữa chừng | Lệch số dư vs sổ cái | `SET XACT_ABORT ON` + `ROLLBACK` | `Scenario03_TransactionRollback...` (PASS) |
| 4 | Tồn kho còn nhưng hết hạn | Xuất nhầm vật tư hết hạn | `WHERE ExpiryDate >= @Today AND Status = 'AVAILABLE'` | `Scenario04_ExpiredLot...` (PASS) |
| 5 | Tự phê duyệt điều chỉnh | Gian lận kiểm kê | SoD check `@ReqBy = @ActorUserId` + audit log | `Scenario05_SelfApproval...` (PASS) |
| 6 | Payload SQL Injection | Mất/rò rỉ dữ liệu | Parameterized queries Dapper | `Scenario06_SqlInjection...` (PASS) |
| 7 | Thu hồi lô bị lỗi | Tiếp tục xuất lô lỗi | `usp_RecallLot` → `Status = 'RECALLED'` + notification | `Scenario11_LotRecall...` (PASS) |
| 8 | Mất dữ liệu / DR | Downtime kéo dài | `BACKUP WITH CHECKSUM` + `RESTORE VERIFYONLY` | Verify 914 pages, 16=16 items, 5=5 tx |
| 9 | 2 BN đặt trùng slot | Double booking | Filtered unique index `UX_Appointments_Doctor_Slot_Active` | `SqlServer_ConcurrentDoubleBooking...` (PASS) |
| 10 | Hủy lịch đồng thời đổi lịch | Lost update | EF Core `ROWVERSION` → `DbUpdateConcurrencyException` | `SqlServer_RowVersion_Detects...` (PASS) |
