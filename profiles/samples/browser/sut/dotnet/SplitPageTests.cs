using System.Net;
using System.Net.Sockets;
using Microsoft.Playwright;

namespace Tally.Browser;

/// <summary>Loads the local page in Chromium and splits a bill.</summary>
public class SplitPageTests
{
    // Serves site/index.html on a free port until the test ends.
    private static (HttpListener Listener, string Url) Serve()
    {
        var probe = new TcpListener(IPAddress.Loopback, 0);
        probe.Start();
        var port = ((IPEndPoint)probe.LocalEndpoint).Port;
        probe.Stop();
        var url = $"http://127.0.0.1:{port}/";
        var listener = new HttpListener();
        listener.Prefixes.Add(url);
        listener.Start();
        var html = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "../../../../site/index.html"));
        _ = Task.Run(async () =>
        {
            while (listener.IsListening)
            {
                var context = await listener.GetContextAsync();
                context.Response.ContentType = "text/html";
                await context.Response.OutputStream.WriteAsync(html);
                context.Response.Close();
            }
        });
        return (listener, url);
    }

    [Fact]
    public async Task SplitsABill()
    {
        var (listener, url) = Serve();
        try
        {
            using var playwright = await Playwright.CreateAsync();
            await using var browser = await playwright.Chromium.LaunchAsync();
            var page = await browser.NewPageAsync();
            await page.GotoAsync(url);
            await Assertions.Expect(page).ToHaveTitleAsync("Tally");
            await page.GetByRole(AriaRole.Button, new() { Name = "Split" }).ClickAsync();
            await Assertions.Expect(page.Locator("#shares li")).ToHaveTextAsync(["3.34", "3.33", "3.33"]);
        }
        finally
        {
            listener.Stop();
        }
    }
}
