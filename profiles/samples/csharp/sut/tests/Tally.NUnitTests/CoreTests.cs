namespace Tally.NUnitTests;

public class CoreTests
{
    [TestCase("12.34", 1234)]
    [TestCase("12", 1200)]
    public void ParsesAmounts(string text, long cents) =>
        Assert.That(Core.ParseAmount(text), Is.EqualTo(cents));

    [Test]
    public void SplitsWithLeftoverCentsFirst() =>
        Assert.That(Core.Split(1000, 3), Is.EqualTo(new long[] { 334, 333, 333 }));

    [Test]
    public void RejectsZeroPeople() =>
        Assert.Throws<ArgumentOutOfRangeException>(() => Core.Split(1000, 0));
}
