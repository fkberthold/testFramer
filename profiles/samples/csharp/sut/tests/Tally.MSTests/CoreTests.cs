namespace Tally.MSTests;

[TestClass]
public class CoreTests
{
    [TestMethod]
    [DataRow("12.34", 1234L)]
    [DataRow("12", 1200L)]
    public void ParsesAmounts(string text, long cents) =>
        Assert.AreEqual(cents, Core.ParseAmount(text));

    [TestMethod]
    public void SplitsWithLeftoverCentsFirst() =>
        CollectionAssert.AreEqual(new long[] { 334, 333, 333 }, Core.Split(1000, 3));

    [TestMethod]
    public void RejectsZeroPeople() =>
        Assert.ThrowsExactly<ArgumentOutOfRangeException>(() => Core.Split(1000, 0));
}
