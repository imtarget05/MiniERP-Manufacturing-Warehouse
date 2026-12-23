# Hướng dẫn phỏng vấn, kịch bản demo & email ứng tuyển (Bệnh viện Hùng Vương)

## 1. Giới thiệu bản thân (2 phút – English)
> "Hello, I'm Binh Tan, a Computer Networks and Communications graduate from UIT – VNU-HCM. I focus on backend engineering with C#, ASP.NET Core 8, and Microsoft SQL Server. Recently, I upgraded two portfolio projects toward healthcare simulations: **MiniERP Medical Inventory**, where I built a 23-table SQL Server 2022 schema with FEFO allocation, `UPDLOCK/HOLDLOCK` concurrency protection, idempotency, and verified backup/restore; and **Health Tracker .NET API**, where I used EF Core and SQL Server filtered unique indexes to prevent double-booked appointments. I'm excited to apply these practical skills in database integrity, troubleshooting, and enterprise API development to support Hung Vuong Hospital's software systems."

## 2. Kịch bản Demo 3 phút — MiniERP Healthcare (`feature/healthcare-sqlserver`)
1. **Mở Swagger (`http://localhost:5000`) hoặc `dashboard/healthcare.html`**.
2. Đăng nhập bằng `hc_admin` / `hc_warehouse` → nhận Bearer JWT.
3. Gọi `GET /api/healthcare/stock` → giải thích `EligibleQty` tự loại bỏ lô hết hạn (`LOT-SYR-EXP-2025`, 50 đơn vị) và lô cách ly (`LOT-MSK-QUAR-01`).
4. Gọi `POST /api/healthcare/goods-receipts` 2 lần với cùng `IdempotencyKey` → lần 2 trả `409 ERR_DUPLICATE_REPLAY`.
5. Demo concurrency: chạy `HealthcareSqlServerIntegrationTests.Scenario01_ConcurrentIssue_TwoRequests80From100_PreventNegativeStock` → 2 luồng cùng xuất 80 từ 100 → đúng 1 thành công, 1 `ERR_INSUFFICIENT_STOCK`, tồn kho = 20.
6. Demo kiểm kê & Separation of Duties: `hc_warehouse` tự phê duyệt phiếu của mình → `403 ERR_APPROVAL_SELF_DENIED` + ghi `AuditLogs`.
7. Mở SSMS chạy `sql/sqlserver/04_query_showcase.sql` → bật `Ctrl+M` xem **Index Seek** trên `IX_InventoryLots_FEFO`.

## 3. Kịch bản Demo 3 phút — Health Tracker `.NET 8` (`feature/dotnet-healthcare-api`)
1. Mở `services/healthcare-dotnet-api/HealthcareApi.sln`.
2. Giải thích filtered unique index `UX_Appointments_Doctor_Slot_Active` (`WHERE [Status] <> N'CANCELLED'`) trong `HealthcareDbContext.cs`.
3. Chạy `dotnet test` → 2 test SQL Server 2022 concurrency PASS: đặt trùng lịch chỉ 1 thắng, hủy xong đặt lại được; và `RowVer` bắt xung đột cancel vs reschedule.
4. Giải thích cách `frontend/lib/services/healthcare_dotnet_api.dart` kết nối từ Flutter mà không phá vỡ Firebase/Node.js cũ.

## 4. Mapping yêu cầu tuyển dụng ↔ Minh chứng thật
| Yêu cầu | Minh chứng mã nguồn / test |
|---|---|
| C# & ASP.NET Core | `src/Healthcare/*`, `services/healthcare-dotnet-api/src/Program.cs` |
| SQL Server & T-SQL | `sql/sqlserver/01_schema.sql`..`04_query_showcase.sql` (23 bảng, 3 view, 5 proc) |
| Dapper vs EF Core/LINQ | Dapper ở MiniERP; EF Core + LINQ ở Health Tracker |
| Transaction / Concurrency | `usp_IssueStockFefo` (`UPDLOCK, HOLDLOCK`), `RowVersion`, filtered unique index |
| Testing & Security | 232/232 MiniERP tests + 6/6 Health Tracker tests; PBKDF2 SHA-256, RBAC, parameterized SQL |
| Visual Studio & SSMS | `MiniERP.sln`, `HealthcareApi.sln`, `launchSettings.json`, `visual-studio-sqlserver-guide.md` |

## 5. Email ứng tuyển (Draft)
- **Tiêu đề**: Ứng tuyển vị trí Kỹ sư Công nghệ Phần mềm (.NET / SQL Server) – Mai Nguyễn Bình Tân
- **Nội dung**: Đính kèm CV Harvard (`CV_HARVARD_EN.md`), link GitHub 2 repo và ghi rõ 2 nhánh `feature/healthcare-sqlserver` & `feature/dotnet-healthcare-api` để bộ phận kỹ thuật kiểm tra trực tiếp. *(Không tuyên bố đã triển khai bệnh viện thật hay kinh nghiệm lâm sàng.)*
