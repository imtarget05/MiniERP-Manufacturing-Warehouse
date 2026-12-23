# Hướng dẫn mở và debug bằng Visual Studio 2022 & SSMS (Windows)

> Lưu ý: Kiểm thử tự động trong môi trường Linux đã xác nhận `MiniERP.sln` và `HealthcareApi.sln` build/test sạch qua `.NET CLI`. Việc mở GUI Visual Studio 2022 và SSMS cần thực hiện trên máy Windows.

## 1. Visual Studio 2022 — MiniERP Healthcare
1. Mở file [MiniERP.sln](../../MiniERP.sln).
2. Chuột phải Solution → **Restore NuGet Packages**.
3. Khởi động SQL Server 2022 cục bộ (hoặc `docker compose -f docker-compose.sqlserver.yml up -d sqlserver`).
4. Thiết lập biến môi trường hoặc **Manage User Secrets** trên project `MiniERP.Api`:
   ```json
   {
     "ConnectionStrings": {
       "SqlServer": "Server=localhost,1433;Database=MiniERP_Healthcare;User Id=sa;Password=<DEV_PASSWORD>;TrustServerCertificate=True;Encrypt=True;"
     }
   }
   ```
5. Chạy lần lượt 3 file SQL trong SSMS (hoặc `sqlcmd -I`):
   - `sql/sqlserver/01_schema.sql`
   - `sql/sqlserver/02_views_and_procedures.sql`
   - `sql/sqlserver/03_seed.sql`
6. Chọn profile `http` từ `src/Properties/launchSettings.json`, đặt breakpoint tại `src/Healthcare/HealthcareSqlServerService.cs` (`IssueStockFefoAsync`), nhấn **F5**.
7. Mở Swagger UI tại `http://localhost:5000`, gọi `POST /api/healthcare/auth/login` (dùng tài khoản demo trong `03_seed.sql`), sau đó bấm **Authorize** để dán Bearer token.
8. Mở **Test Explorer** → Filter `Category=SqlServerIntegration` (khi đặt biến `MINIERP_TEST_SQLSERVER_DSN`) → chạy toàn bộ test.

## 2. SSMS — Kiểm tra dữ liệu & Execution Plan
1. Kết nối tới `localhost,1433` (SQL Server Authentication, bật **Trust server certificate** cho môi trường dev).
2. Mở `sql/sqlserver/04_query_showcase.sql`.
3. Nhấn **Ctrl+M** (Include Actual Execution Plan) rồi nhấn **F5**.
4. Quan sát **Index Seek** trên `IX_InventoryLots_FEFO` (thay vì Table Scan) và tab **Messages** (`logical reads`, `elapsed time`).
