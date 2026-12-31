using System.Diagnostics;
using System.Text.Json;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.FeatureManagement;
using TicketFlow.OrderingApi.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Configuration.AddJsonFile("/app/config/features.json", optional: true, reloadOnChange: true);

builder.Services.Configure<HostOptions>(options =>
{
    options.ShutdownTimeout = TimeSpan.FromSeconds(25);
});

builder.Services.AddFeatureManagement();

var connectionString = builder.Configuration.GetConnectionString("TicketFlowDb")
    ?? Environment.GetEnvironmentVariable("TICKETFLOW_DB_CONNECTION")
    ?? string.Empty;

if (!string.IsNullOrWhiteSpace(connectionString))
{
    builder.Services.AddDbContext<OrderingDbContext>(o => o.UseSqlServer(connectionString));
}

builder.Services.AddHealthChecks()
    .AddCheck("self", () => HealthCheckResult.Healthy("Process is alive"), tags: ["live"])
    .AddCheck("database", () =>
    {
        if (string.Equals(Environment.GetEnvironmentVariable("SIMULATE_DEP_DOWN"), "true", StringComparison.OrdinalIgnoreCase))
            return HealthCheckResult.Unhealthy("Simulated dependency outage");

        if (string.IsNullOrWhiteSpace(connectionString))
        {
            return builder.Environment.IsDevelopment()
                ? HealthCheckResult.Healthy("Running in local Development fallback mode")
                : HealthCheckResult.Unhealthy("TICKETFLOW_DB_CONNECTION is required outside Development");
        }

        try
        {
            var opts = new DbContextOptionsBuilder<OrderingDbContext>().UseSqlServer(connectionString).Options;
            using var db = new OrderingDbContext(opts);
            return db.Database.CanConnect()
                ? HealthCheckResult.Healthy("SQL Server reachable")
                : HealthCheckResult.Unhealthy("SQL Server unreachable");
        }
        catch (Exception ex)
        {
            return HealthCheckResult.Unhealthy("SQL Server check failed", ex);
        }
    }, tags: ["ready"]);

var app = builder.Build();

long totalRequests = 0;
long errorRequests = 0;
long totalLatencyMs = 0;

app.Use(async (ctx, next) =>
{
    var sw = Stopwatch.StartNew();
    Interlocked.Increment(ref totalRequests);
    await next();
    sw.Stop();
    Interlocked.Add(ref totalLatencyMs, sw.ElapsedMilliseconds);
    if (ctx.Response.StatusCode >= 500)
        Interlocked.Increment(ref errorRequests);
});

static Task WriteHealthJson(HttpContext ctx, HealthReport report)
{
    ctx.Response.ContentType = "application/json";
    var payload = new
    {
        status = report.Status.ToString(),
        service = "TicketFlow.OrderingApi",
        version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev",
        slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
        checks = report.Entries.Select(e => new { name = e.Key, status = e.Value.Status.ToString(), description = e.Value.Description })
    };
    return ctx.Response.WriteAsync(JsonSerializer.Serialize(payload));
}

app.MapHealthChecks("/health/live", new HealthCheckOptions
{
    Predicate = r => r.Tags.Contains("live"),
    ResponseWriter = WriteHealthJson
});

app.MapHealthChecks("/health/ready", new HealthCheckOptions
{
    Predicate = r => r.Tags.Contains("ready"),
    ResponseWriter = WriteHealthJson
});

app.MapGet("/metrics", () =>
{
    var reqs = Interlocked.Read(ref totalRequests);
    var errs = Interlocked.Read(ref errorRequests);
    var avgMs = reqs > 0 ? Math.Round((double)Interlocked.Read(ref totalLatencyMs) / reqs, 2) : 0;
    return Results.Ok(new
    {
        service = "TicketFlow.OrderingApi",
        version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev",
        slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
        working_set_mb = Math.Round(Environment.WorkingSet / (1024.0 * 1024.0), 2),
        total_requests = reqs,
        error_requests = errs,
        avg_latency_ms = avgMs
    });
});

app.MapGet("/api/ordering/version", () => Results.Ok(new
{
    service = "TicketFlow.OrderingApi",
    version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev",
    git_sha = Environment.GetEnvironmentVariable("GIT_SHA") ?? "unknown",
    slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
    environment = app.Environment.EnvironmentName,
    hostname = Environment.MachineName
}));

app.MapGet("/api/features", async (IFeatureManager features) => Results.Ok(new
{
    flashDiscounts = await features.IsEnabledAsync("FlashDiscounts"),
    maintenanceBanner = await features.IsEnabledAsync("MaintenanceBanner")
}));

app.MapGet("/api/orders", async (IServiceProvider sp, CancellationToken ct) =>
{
    var db = sp.GetService<OrderingDbContext>();
    if (db is null) return Results.Ok(Array.Empty<TicketOrder>());

    var orders = await db.Orders.AsNoTracking().OrderByDescending(x => x.Id).Take(50).ToListAsync(ct);
    return Results.Ok(orders);
});

app.MapPost("/api/orders", async (CreateOrderRequest req, IServiceProvider sp, IFeatureManager features, CancellationToken ct) =>
{
    if (int.TryParse(Environment.GetEnvironmentVariable("SIMULATE_LATENCY_MS"), out var delayMs) && delayMs > 0)
        await Task.Delay(delayMs, ct);

    if (int.TryParse(Environment.GetEnvironmentVariable("CANARY_ERROR_RATE_PERCENT"), out var errPct)
        && errPct > 0 && Random.Shared.Next(100) < errPct)
    {
        return Results.Problem("Simulated canary error in OrderingApi", statusCode: 500);
    }

    var discount = await features.IsEnabledAsync("FlashDiscounts");
    var trimmedName = (req.CustomerName ?? string.Empty).Trim();
    var spaceIdx = trimmedName.IndexOf(' ');
    var firstName = spaceIdx > 0 ? trimmedName[..spaceIdx] : trimmedName;
    var lastName = spaceIdx > 0 ? trimmedName[(spaceIdx + 1)..].Trim() : string.Empty;
    if (firstName.Length > 100) firstName = firstName[..100];
    if (lastName.Length > 100) lastName = lastName[..100];

    var order = new TicketOrder
    {
        EventId = req.EventId,
        EventTitle = req.EventTitle,
        CustomerName = trimmedName,
        FirstName = firstName,
        LastName = lastName,
        Quantity = req.Quantity,
        TotalPrice = OrderPricingCalculator.CalculateTotal(req.UnitPrice, req.Quantity, discount),
        CreatedAtUtc = DateTime.UtcNow
    };

    var db = sp.GetService<OrderingDbContext>();
    if (db is not null)
    {
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);
    }
    else if (!app.Environment.IsDevelopment())
    {
        return Results.Problem("Ordering database is not configured.", statusCode: 503);
    }

    return Results.Created($"/api/orders/{order.Id}", order);
});

app.MapPost("/api/orders/checkout", async (CancellationToken ct) =>
{
    await Task.Delay(TimeSpan.FromSeconds(2), ct);
    return Results.Ok(new
    {
        status = "completed",
        slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
        version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev"
    });
});

app.Run();

public sealed record CreateOrderRequest(int EventId, string EventTitle, string CustomerName, int Quantity, decimal UnitPrice);
