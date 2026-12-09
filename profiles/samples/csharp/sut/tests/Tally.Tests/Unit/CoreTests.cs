namespace Tally.Tests.Unit;

public class CoreTests
{
    [Theory]
    [InlineData("12.34", 1234)]
    [InlineData("12.3", 1230)]
    [InlineData("12", 1200)]
    [InlineData("0.05", 5)]
    public void ParsesAmounts(string text, long cents) =>
        Assert.Equal(cents, Core.ParseAmount(text));

    [Theory]
    [InlineData("")]
    [InlineData("-1")]
    [InlineData("1.234")]
    [InlineData("abc")]
    public void RejectsNonAmounts(string text) =>
        Assert.Throws<FormatException>(() => Core.ParseAmount(text));

    [Fact]
    public void FormatsCents() => Assert.Equal("7.05", Core.FormatAmount(705));

    [Fact]
    public void SplitsWithLeftoverCentsFirst() =>
        Assert.Equal([334L, 333L, 333L], Core.Split(1000, 3));

    [Fact]
    public void RejectsZeroPeople() =>
        Assert.Throws<ArgumentOutOfRangeException>(() => Core.Split(1000, 0));
}
