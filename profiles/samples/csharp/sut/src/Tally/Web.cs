namespace Tally;

/// <summary>HTTP API: GET /split?total=10.00&amp;people=3 returns the shares as JSON.</summary>
public static class Web
{
    /// <summary>Answers a /split query with a status code and a JSON body.</summary>
    public static IResult Handle(string? total, string? people)
    {
        try
        {
            var shares = Core.Split(Core.ParseAmount(total ?? ""), int.Parse(people ?? ""));
            return Results.Ok(new { shares = shares.Select(Core.FormatAmount) });
        }
        catch (Exception err) when (err is FormatException or ArgumentOutOfRangeException)
        {
            return Results.BadRequest(new { error = err.Message });
        }
    }

    public static void Map(WebApplication app)
    {
        app.MapGet("/split", (string? total, string? people) => Handle(total, people));
    }
}
