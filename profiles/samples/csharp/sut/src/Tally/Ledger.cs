using Npgsql;

namespace Tally;

/// <summary>Stores who paid what in PostgreSQL.</summary>
public class Ledger(string connectionString)
{
    public async Task EnsureSchemaAsync()
    {
        await using var conn = await OpenAsync();
        await using var cmd = new NpgsqlCommand(
            "CREATE TABLE IF NOT EXISTS payments (name text NOT NULL, cents bigint NOT NULL)", conn);
        await cmd.ExecuteNonQueryAsync();
    }

    public async Task AddAsync(string name, long cents)
    {
        await using var conn = await OpenAsync();
        await using var cmd = new NpgsqlCommand("INSERT INTO payments (name, cents) VALUES ($1, $2)", conn);
        cmd.Parameters.AddWithValue(name);
        cmd.Parameters.AddWithValue(cents);
        await cmd.ExecuteNonQueryAsync();
    }

    public async Task<long> TotalAsync()
    {
        await using var conn = await OpenAsync();
        await using var cmd = new NpgsqlCommand("SELECT coalesce(sum(cents), 0)::bigint FROM payments", conn);
        return (long)(await cmd.ExecuteScalarAsync())!;
    }

    private async Task<NpgsqlConnection> OpenAsync()
    {
        var conn = new NpgsqlConnection(connectionString);
        await conn.OpenAsync();
        return conn;
    }
}
