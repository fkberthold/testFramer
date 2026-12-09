using System.Diagnostics;

namespace Tally.Tests.E2E;

/// <summary>Runs the built app as its own process and checks stdout and exit code.</summary>
public class CliProcessTests
{
    // The test runs from tests/Tally.Tests/bin/<config>/<tfm>/, and the app's
    // build output sits at the same <config>/<tfm> under src/Tally/bin.
    private static string AppDll()
    {
        var output = new DirectoryInfo(AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar));
        var tfm = output.Name;
        var config = output.Parent!.Name;
        return Path.GetFullPath(Path.Combine(output.FullName, "../../../../../src/Tally/bin", config, tfm, "Tally.dll"));
    }

    private static (int Code, string Out, string Err) Run(params string[] args)
    {
        var start = new ProcessStartInfo(Environment.GetEnvironmentVariable("DOTNET_HOST_PATH") ?? "dotnet")
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        start.ArgumentList.Add(AppDll());
        foreach (var arg in args)
        {
            start.ArgumentList.Add(arg);
        }
        using var process = Process.Start(start)!;
        var stdout = process.StandardOutput.ReadToEnd();
        var stderr = process.StandardError.ReadToEnd();
        process.WaitForExit();
        return (process.ExitCode, stdout, stderr);
    }

    [Fact]
    public void SplitsFromTheCommandLine()
    {
        var (code, stdout, _) = Run("split", "10.00", "3");
        Assert.Equal(0, code);
        Assert.Equal("3.34 3.33 3.33", stdout.Trim());
    }

    [Fact]
    public void ExitsTwoOnBadInput()
    {
        var (code, _, stderr) = Run("split", "ten", "3");
        Assert.Equal(2, code);
        Assert.Contains("not an amount", stderr);
    }
}
