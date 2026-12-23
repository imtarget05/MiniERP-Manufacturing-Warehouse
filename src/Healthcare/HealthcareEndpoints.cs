using System.Security.Claims;
using Microsoft.AspNetCore.Mvc;
using MiniERP.Api.Services;

namespace MiniERP.Api.Healthcare;

/// <summary>
/// Minimal API route group for SQL Server 2022 healthcare inventory simulation.
/// All existing Oracle /api/* endpoints remain untouched and preserved.
/// </summary>
public static class HealthcareEndpoints
{
    public static WebApplication MapHealthcareEndpoints(this WebApplication app)
    {
        var group = app.MapGroup("/api/healthcare").WithTags("Healthcare Inventory (SQL Server)");

        // Health probe (database connectivity check)
        group.MapGet("/health", async (HealthcareSqlServerService db, CancellationToken ct) =>
        {
            var (healthy, message) = await db.CheckHealthAsync(ct);
            return Results.Json(new
            {
                provider = "sqlserver",
                status = healthy ? "healthy" : "unhealthy",
                detail = message
            }, statusCode: healthy ? StatusCodes.Status200OK : StatusCodes.Status503ServiceUnavailable);
        }).AllowAnonymous();

        // Authentication backed by SQL Server dbo.Users + PBKDF2 SHA-256
        group.MapPost("/auth/login", async (
            [FromBody] HealthcareAuthRequest req,
            HealthcareSqlServerService db,
            TokenService tokens) =>
        {
            if (string.IsNullOrWhiteSpace(req.Username) || string.IsNullOrEmpty(req.Password))
                return Results.BadRequest(new { success = false, errorCode = "INVALID_LOGIN_INPUT" });

            try
            {
                var user = await db.AuthenticateAsync(req.Username, req.Password);
                if (user is null)
                    return Results.Json(new { success = false, errorCode = "INVALID_CREDENTIALS" },
                        statusCode: StatusCodes.Status401Unauthorized);

                var issued = tokens.Issue(new AuthenticatedUser(
                    user.UserId, user.Username, user.FullName, user.DepartmentCode, user.Roles));

                return Results.Ok(new
                {
                    accessToken = issued.Token,
                    tokenType = "Bearer",
                    expiresAtUtc = issued.ExpiresAtUtc,
                    user
                });
            }
            catch (HealthcareBusinessException ex)
            {
                return Results.Json(new { success = false, errorCode = ex.BusinessCode, message = ex.Message },
                    statusCode: ex.StatusCode);
            }
        }).AllowAnonymous();

        // Stock & low-stock report (parameterized SQL)
        group.MapGet("/stock", async (
            [FromQuery] string? search,
            [FromQuery] bool lowStockOnly,
            HealthcareSqlServerService db) =>
            await ExecuteAsync(async () => Results.Ok(await db.GetStockAsync(search, lowStockOnly))))
        .RequireAuthorization();

        // Near-expiry, expired, quarantined & recalled lots
        group.MapGet("/lots/alerts", async (
            [FromQuery] int? days,
            HealthcareSqlServerService db) =>
            await ExecuteAsync(async () => Results.Ok(await db.GetNearExpiryLotsAsync(days ?? 90))))
        .RequireAuthorization();

        // Goods receipt with idempotency, PO validation, expiry check & ledger write
        group.MapPost("/goods-receipts", async (
            [FromBody] GoodsReceiptRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "WAREHOUSE", "PROCUREMENT", "ERP_ADMIN", "WAREHOUSE_OPERATOR"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            var idempKey = req.IdempotencyKey ?? ctx.Request.Headers["Idempotency-Key"].FirstOrDefault();
            return await ExecuteAsync(async () =>
            {
                var result = await db.ReceiveGoodsAsync(req with { IdempotencyKey = idempKey }, userId, username, corrId);
                return Results.Created($"/api/healthcare/goods-receipts/{result.TransactionNo}", result);
            });
        }).RequireAuthorization();

        // FEFO stock issuance with concurrency protection & rollback safety
        group.MapPost("/issues/fefo", async (
            [FromBody] IssueStockRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "WAREHOUSE", "ERP_ADMIN", "WAREHOUSE_OPERATOR"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            var idempKey = req.IdempotencyKey ?? ctx.Request.Headers["Idempotency-Key"].FirstOrDefault();
            return await ExecuteAsync(async () =>
                Results.Ok(await db.IssueStockFefoAsync(req with { IdempotencyKey = idempKey }, userId, username, corrId)));
        }).RequireAuthorization();

        // Atomic stock transfer between warehouses
        group.MapPost("/transfers", async (
            [FromBody] TransferStockRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "WAREHOUSE", "ERP_ADMIN", "WAREHOUSE_OPERATOR"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            return await ExecuteAsync(async () =>
            {
                var txNo = await db.TransferStockAsync(req, userId, username, corrId);
                return Results.Ok(new { transactionNo = txNo, status = "TRANSFERRED" });
            });
        }).RequireAuthorization();

        // Lot recall (blocks FEFO issuance & creates department notifications)
        group.MapPost("/lots/{lotId:int}/recall", async (
            int lotId,
            [FromBody] RecallLotRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "APPROVER", "WAREHOUSE", "ERP_ADMIN"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            return await ExecuteAsync(async () =>
            {
                await db.RecallLotAsync(lotId, req.Reason, userId, username, corrId);
                return Results.Ok(new { lotId, status = "RECALLED" });
            });
        }).RequireAuthorization();

        // Stock adjustments (propose -> independent approve)
        group.MapPost("/adjustments", async (
            [FromBody] CreateAdjustmentRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "WAREHOUSE", "ERP_ADMIN", "WAREHOUSE_OPERATOR"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            return await ExecuteAsync(async () =>
            {
                var id = await db.CreateStockAdjustmentAsync(req, userId, username, corrId);
                return Results.Created($"/api/healthcare/adjustments/{id}", new { adjustmentId = id, status = "PENDING" });
            });
        }).RequireAuthorization();

        group.MapPost("/adjustments/{adjustmentId:int}/decision", async (
            int adjustmentId,
            [FromBody] DecideAdjustmentRequest req,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "APPROVER", "ERP_ADMIN"))
                return Forbidden();

            var (userId, username, corrId) = ReadActor(ctx);
            return await ExecuteAsync(async () =>
            {
                await db.DecideStockAdjustmentAsync(adjustmentId, req.Approve, userId, username, corrId);
                return Results.Ok(new { adjustmentId, status = req.Approve ? "POSTED" : "REJECTED" });
            });
        }).RequireAuthorization();

        // Reconciliation report (Balance vs Immutable Ledger)
        group.MapGet("/reconciliation", async (HealthcareSqlServerService db, HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "AUDITOR", "APPROVER", "ERP_ADMIN"))
                return Forbidden();

            return await ExecuteAsync(async () => Results.Ok(await db.GetReconciliationDiscrepanciesAsync()));
        }).RequireAuthorization();

        // Audit logs (paginated)
        group.MapGet("/audit-logs", async (
            [FromQuery] int? page,
            [FromQuery] int? pageSize,
            HealthcareSqlServerService db,
            HttpContext ctx) =>
        {
            if (!HasAnyRole(ctx.User, "ADMIN", "AUDITOR", "APPROVER", "ERP_ADMIN"))
                return Forbidden();

            return await ExecuteAsync(async () => Results.Ok(await db.GetAuditLogsAsync(page ?? 1, pageSize ?? 50)));
        }).RequireAuthorization();

        return app;
    }

    private static (int UserId, string Username, string? CorrelationId) ReadActor(HttpContext ctx)
    {
        var sub = ctx.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? ctx.User.FindFirstValue("sub");
        var userId = int.TryParse(sub, out var parsed) ? parsed : 0;
        var username = ctx.User.Identity?.Name ?? "unknown";
        var corrId = ctx.Items.TryGetValue(CorrelationIdMiddleware.ItemName, out var c) ? c?.ToString() : null;
        return (userId, username, corrId);
    }

    private static bool HasAnyRole(ClaimsPrincipal user, params string[] roles) =>
        roles.Any(user.IsInRole);

    private static IResult Forbidden() => Results.Json(
        new { success = false, errorCode = "AUTH_FORBIDDEN", message = "Role is not permitted for this operation." },
        statusCode: StatusCodes.Status403Forbidden);

    private static async Task<IResult> ExecuteAsync(Func<Task<IResult>> action)
    {
        try
        {
            return await action();
        }
        catch (HealthcareBusinessException ex)
        {
            return Results.Json(new
            {
                success = false,
                errorCode = ex.BusinessCode,
                sqlError = ex.SqlErrorNumber,
                message = ex.Message
            }, statusCode: ex.StatusCode);
        }
        catch (Exception)
        {
            return Results.Json(new
            {
                success = false,
                errorCode = "ERR_SERVICE_UNAVAILABLE",
                message = "Healthcare inventory database operation failed."
            }, statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    }
}
