# Hướng dẫn triển khai IIS & Windows Server (ASP.NET Core 8 + SQL Server)

## 1. Yêu cầu môi trường
- Windows Server 2019/2022 hoặc Windows 11 Pro (IIS bật sẵn).
- **.NET 8 Hosting Bundle** (bao gồm `AspNetCoreModuleV2`).
- SQL Server 2022 (Standard/Express/Developer cho môi trường thử nghiệm).

## 2. Publish ứng dụng
```powershell
dotnet publish src/MiniERP.Api.csproj -c Release -o C:\inetpub\minierp-api
```

## 3. Cấu hình IIS Application Pool & Site
1. Mở **IIS Manager** → tạo Application Pool mới:
   - Name: `MiniErpApiPool`
   - .NET CLR version: **No Managed Code**
   - Managed pipeline mode: **Integrated**
2. Tạo Website / Application trỏ tới `C:\inetpub\minierp-api`.
3. Cấp quyền đọc (`Read & Execute`) cho tài khoản `IIS AppPool\MiniErpApiPool`.
4. Cấu hình biến môi trường production (KHÔNG hardcode trong `appsettings.json`):
   - `ASPNETCORE_ENVIRONMENT=Production`
   - `JWT_SIGNING_KEY=<secret >= 32 bytes>`
   - `ConnectionStrings__SqlServer=<encrypted/managed connection string>`
5. Kiểm tra `web.config` được sinh tự động bởi `dotnet publish` (sử dụng `hostingModel="inprocess"`).

## 4. Checklist khắc phục lỗi IIS thường gặp
- **HTTP 500.19**: Chưa cài `.NET 8 Hosting Bundle` hoặc `web.config` lỗi XML.
- **HTTP 500.30 (In-Process Start Failure)**: Thiếu `JWT_SIGNING_KEY` ở `Production` hoặc sai connection string — bật `stdoutLogEnabled="true"` tạm thời để xem log rồi tắt ngay sau khi sửa.
- **SQL Login Failed (18456)**: Kiểm tra quyền login của SQL user hoặc firewall cổng `1433`.
