using Testcontainers.PostgreSql;

namespace Tally.Tests.Component;

/// <summary>Runs the ledger against PostgreSQL in Docker.</summary>
public sealed class LedgerContainerTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer postgres = new PostgreSqlBuilder("postgres:15-alpine").Build();

    public async ValueTask InitializeAsync() => await postgres.StartAsync();

    public async ValueTask DisposeAsync() => await postgres.DisposeAsync();

    [Fact]
    public async Task TotalsPayments()
    {
        var ledger = new Ledger(postgres.GetConnectionString());
        await ledger.EnsureSchemaAsync();
        await ledger.AddAsync("ana", 1250);
        await ledger.AddAsync("bo", 750);
        Assert.Equal(2000, await ledger.TotalAsync());
    }
}
