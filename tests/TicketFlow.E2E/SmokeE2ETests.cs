using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.Playwright;
using Xunit;

namespace TicketFlow.E2E;

public sealed class SmokeE2ETests
{
    private static string BaseUrl =>
        Environment.GetEnvironmentVariable("APP_BASE_URL")?.TrimEnd('/') ?? "http://localhost:8080";

    private static string? RingHeader =>
        Environment.GetEnvironmentVariable("TEST_RING_HEADER");

    private static bool ExpectSeededEvents =>
        string.Equals(Environment.GetEnvironmentVariable("EXPECT_SEEDED_EVENTS"), "true", StringComparison.OrdinalIgnoreCase);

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

        var envBadge = (await page.Locator("[data-testid='env-badge']").InnerTextAsync()).Trim();
        var versionBadge = (await page.Locator("[data-testid='version-badge']").InnerTextAsync()).Trim();
        var slotBadge = (await page.Locator("[data-testid='slot-badge']").InnerTextAsync()).Trim();

        Assert.True(
            envBadge.Contains("STAGING", StringComparison.OrdinalIgnoreCase) ||
            envBadge.Contains("PRODUCTION", StringComparison.OrdinalIgnoreCase),
            $"Unexpected runtime environment badge: '{envBadge}'");
        Assert.False(envBadge.Contains("UNKNOWN", StringComparison.OrdinalIgnoreCase) || envBadge.Contains("LOCAL", StringComparison.OrdinalIgnoreCase),
            $"Runtime config was not injected properly: '{envBadge}'");
        Assert.False(string.IsNullOrWhiteSpace(versionBadge), "Expected version badge to be populated.");
        Assert.False(string.IsNullOrWhiteSpace(slotBadge), "Expected slot badge to be populated.");

        using var http = new HttpClient { BaseAddress = new Uri(BaseUrl) };
        if (!string.IsNullOrWhiteSpace(RingHeader))
            http.DefaultRequestHeaders.Add("X-Ring", RingHeader);

        var eventsRes = await http.GetAsync("/api/catalog/events");
        Assert.True(eventsRes.IsSuccessStatusCode, $"GET /api/catalog/events failed: {(int)eventsRes.StatusCode}");
        var eventsJson = await eventsRes.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(eventsJson);
        Assert.Equal(JsonValueKind.Array, doc.RootElement.ValueKind);

        if (ExpectSeededEvents)
        {
            await page.WaitForSelectorAsync("[data-testid='event-card']", new() { Timeout = 10000 });
            var count = await page.Locator("[data-testid='event-card']").CountAsync();
            Assert.True(count > 0, "Expected at least one seeded event card in Staging.");
        }
        else
        {
            Assert.DoesNotContain("Staging DevOps Summit", eventsJson, StringComparison.OrdinalIgnoreCase);
        }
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
