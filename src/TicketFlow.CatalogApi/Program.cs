using System.Diagnostics;
using System.Text.Json;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using TicketFlow.CatalogApi.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<HostOptions>(options =>
{
    options.ShutdownTimeout = TimeSpan.FromSeconds(25);
});

var connectionString = builder.Configuration.GetConnectionString("TicketFlowDb")
    ?? Environment.GetEnvironmentVariable("TICKETFLOW_DB_CONNECTION")
    ?? string.Empty;

if (!string.IsNullOrWhiteSpace(connectionString))
{
    builder.Services.AddDbContext<CatalogDbContext>(o => o.UseSqlServer(connectionString));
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
            var opts = new DbContextOptionsBuilder<CatalogDbContext>().UseSqlServer(connectionString).Options;
            using var db = new CatalogDbContext(opts);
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
        service = "TicketFlow.CatalogApi",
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
        service = "TicketFlow.CatalogApi",
        version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev",
        slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
        working_set_mb = Math.Round(Environment.WorkingSet / (1024.0 * 1024.0), 2),
        total_requests = reqs,
        error_requests = errs,
        avg_latency_ms = avgMs
    });
});

app.MapGet("/api/catalog/version", () => Results.Ok(new
{
    service = "TicketFlow.CatalogApi",
    version = Environment.GetEnvironmentVariable("APP_VERSION") ?? "dev",
    git_sha = Environment.GetEnvironmentVariable("GIT_SHA") ?? "unknown",
    slot = Environment.GetEnvironmentVariable("DEPLOYMENT_SLOT") ?? "local",
    environment = app.Environment.EnvironmentName,
    hostname = Environment.MachineName
}));

app.MapGet("/api/catalog/events", async (IServiceProvider sp, CancellationToken ct) =>
{
    if (int.TryParse(Environment.GetEnvironmentVariable("SIMULATE_LATENCY_MS"), out var delayMs) && delayMs > 0)
        await Task.Delay(delayMs, ct);

    if (int.TryParse(Environment.GetEnvironmentVariable("CANARY_ERROR_RATE_PERCENT"), out var errPct)
        && errPct > 0 && Random.Shared.Next(100) < errPct)
    {
        return Results.Problem("Simulated canary degradation in CatalogApi", statusCode: 500);
    }

    var db = sp.GetService<CatalogDbContext>();
    if (db is not null)
    {
        try
        {
            var items = await db.Events.Include(x => x.Category).AsNoTracking().ToListAsync(ct);
            if (items.Count > 0 || !app.Environment.IsDevelopment())
                return Results.Ok(items);
        }
        catch (Exception ex) when (app.Environment.IsDevelopment())
        {
            app.Logger.LogWarning(ex, "Falling back to sample catalog events in Development.");
        }
    }
    else if (!app.Environment.IsDevelopment())
    {
        return Results.Problem("Catalog database is not configured.", statusCode: 503);
    }

    return Results.Ok(new[]
    {
        new { Id = 1, Title = "DevOps Days Cairo 2027", Venue = "Tech Arena", TicketPrice = 49.00m, Category = new { Id = 2, Name = "Tech Conferences" } },
        new { Id = 2, Title = "Cloud Native Live Summit", Venue = "Main Hall", TicketPrice = 79.00m, Category = new { Id = 2, Name = "Tech Conferences" } }
    });
});

app.Run();
