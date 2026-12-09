using Tally;

// "Tally split <total> <people>" prints each share. Anything else starts the
// web API, which is also how WebApplicationFactory starts it in tests.
if (args.Length > 0 && args[0] == "split")
{
    return Cli.Run(args[1..], Console.Out, Console.Error);
}

var app = WebApplication.CreateBuilder(args).Build();
Web.Map(app);
app.Run();
return 0;

public static class Cli
{
    public static int Run(string[] args, TextWriter stdout, TextWriter stderr)
    {
        if (args.Length != 2)
        {
            stderr.WriteLine("usage: Tally split <total> <people>");
            return 2;
        }
        try
        {
            var shares = Core.Split(Core.ParseAmount(args[0]), int.Parse(args[1]));
            stdout.WriteLine(string.Join(" ", shares.Select(Core.FormatAmount)));
            return 0;
        }
        catch (Exception err) when (err is FormatException or ArgumentOutOfRangeException)
        {
            stderr.WriteLine($"tally: {err.Message}");
            return 2;
        }
    }
}

public partial class Program;
