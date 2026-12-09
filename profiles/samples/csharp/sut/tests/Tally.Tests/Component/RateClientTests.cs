using WireMock.RequestBuilders;
using WireMock.ResponseBuilders;
using WireMock.Server;
using WireMock.Settings;

namespace Tally.Tests.Component;

/// <summary>Stubs the upstream rate service with WireMock.Net, including its faults.</summary>
public sealed class RateClientTests : IDisposable
{
    private readonly WireMockServer upstream = WireMockServer.Start();
    private readonly RateClient client;

    public RateClientTests()
    {
        client = new RateClient(new HttpClient
        {
            BaseAddress = new Uri(upstream.Url!),
            Timeout = TimeSpan.FromMilliseconds(500),
        });
    }

    public void Dispose() => upstream.Stop();

    private void Upstream(IResponseBuilder response) =>
        upstream.Given(Request.Create().WithPath("/rate/EUR").UsingGet()).RespondWith(response);

    [Fact]
    public async Task ConvertsWithTheUpstreamRate()
    {
        Upstream(Response.Create().WithStatusCode(200).WithBody("0.5"));
        Assert.Equal(500, await client.ConvertAsync(1000, "EUR"));
    }

    [Fact]
    public async Task UpstreamErrorIsUnavailable()
    {
        Upstream(Response.Create().WithStatusCode(503));
        await Assert.ThrowsAsync<RateUnavailableException>(() => client.GetRateAsync("EUR"));
    }

    [Fact]
    public async Task SlowUpstreamTimesOut()
    {
        Upstream(Response.Create().WithBody("0.5").WithDelay(TimeSpan.FromSeconds(2)));
        await Assert.ThrowsAsync<RateUnavailableException>(() => client.GetRateAsync("EUR"));
    }

    [Fact]
    public async Task DroppedConnectionIsUnavailable()
    {
        Upstream(Response.Create().WithFault(FaultType.EMPTY_RESPONSE));
        await Assert.ThrowsAsync<RateUnavailableException>(() => client.GetRateAsync("EUR"));
    }
}
