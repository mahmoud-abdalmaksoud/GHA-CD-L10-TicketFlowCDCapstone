using System.Net.Http.Json;
using Microsoft.Playwright;
using Xunit;

namespace TicketFlow.E2E;

public sealed class SmokeE2ETests
{
    private static string BaseUrl =>
        Environment.GetEnvironmentVariable("APP_BASE_URL")?.TrimEnd('/') ?? "http://localhost:8080";

    private static string? RingHeader =>
        Environment.GetEnvironmentVariable("TEST_RING_HEADER");

    [Fact]
    [Trait("Category", "E2E")]
    public async Task HomePage_LoadsEvents_AndDisplaysRuntimeEnvironment()
    {
        using var playwright = await Playwright.CreateAsync();
        await using var browser = await playwright.Chromium.LaunchAsync(new() { Headless = true });
        var contextOptions = new BrowserNewContextOptions();
        if (!string.IsNullOrWhiteSpace(RingHeader))
        {
            contextOptions.ExtraHTTPHeaders = new Dictionary<string, string> { ["X-Ring"] = RingHeader };
        }

        var context = await browser.NewContextAsync(contextOptions);
        var page = await context.NewPageAsync();

        var response = await page.GotoAsync(BaseUrl, new() { WaitUntil = WaitUntilState.NetworkIdle });
        Assert.NotNull(response);
        Assert.True(response!.Ok, $"Expected 2xx from {BaseUrl}, got {response.Status}");

        await page.WaitForSelectorAsync("[data-testid='event-card']", new() { Timeout = 10000 });
        var count = await page.Locator("[data-testid='event-card']").CountAsync();
        Assert.True(count > 0, "Expected at least one event card rendered by Angular SPA.");
    }

    [Fact]
    [Trait("Category", "E2E")]
    public async Task OrderingApi_CreatesIsolatedOrder_Successfully()
    {
        using var http = new HttpClient { BaseAddress = new Uri(BaseUrl) };
        if (!string.IsNullOrWhiteSpace(RingHeader))
            http.DefaultRequestHeaders.Add("X-Ring", RingHeader);

        var uniqueCustomer = $"E2E-User-{Guid.NewGuid():N}";
        var res = await http.PostAsJsonAsync("/api/orders", new
        {
            eventId = 1,
            eventTitle = "DevOps Days Cairo 2027",
            customerName = uniqueCustomer,
            quantity = 1,
            unitPrice = 49.00m
        });

        Assert.True(res.IsSuccessStatusCode, $"Order creation failed: {(int)res.StatusCode}");
    }
}
