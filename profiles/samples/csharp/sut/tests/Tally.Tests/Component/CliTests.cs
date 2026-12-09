namespace Tally.Tests.Component;

public class CliTests
{
    [Fact]
    public void PrintsShares()
    {
        var stdout = new StringWriter();
        Assert.Equal(0, Cli.Run(["10.00", "3"], stdout, new StringWriter()));
        Assert.Equal("3.34 3.33 3.33", stdout.ToString().Trim());
    }

    [Fact]
    public void ReportsBadInputOnStderr()
    {
        var stderr = new StringWriter();
        Assert.Equal(2, Cli.Run(["ten", "3"], new StringWriter(), stderr));
        Assert.Contains("not an amount", stderr.ToString());
    }
}
