using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Mvc.Testing;

namespace Tally.Tests.Api;

/// <summary>Calls the API in process through WebApplicationFactory.</summary>
public class SplitApiTests(WebApplicationFactory<Program> factory) : IClassFixture<WebApplicationFactory<Program>>
{
    private record Shares(string[] shares);

    [Fact]
    public async Task SplitsATotal()
    {
        var body = await factory.CreateClient().GetFromJsonAsync<Shares>("/split?total=10.00&people=3", TestContext.Current.CancellationToken);
        Assert.Equal(["3.34", "3.33", "3.33"], body!.shares);
    }

    [Fact]
    public async Task RejectsABadAmount()
    {
        var response = await factory.CreateClient().GetAsync("/split?total=ten&people=3", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }
}
