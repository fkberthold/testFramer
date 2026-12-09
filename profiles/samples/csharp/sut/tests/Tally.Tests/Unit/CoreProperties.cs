using FsCheck;
using FsCheck.Xunit;

namespace Tally.Tests.Unit;

public class CoreProperties
{
    [Property(MaxTest = 1000)]
    public bool SharesAddUpToTheTotal(NonNegativeInt total, PositiveInt people) =>
        Core.Split(total.Get, people.Get).Sum() == total.Get;

    [Property(MaxTest = 1000)]
    public bool SharesDifferByAtMostOneCent(NonNegativeInt total, PositiveInt people)
    {
        var shares = Core.Split(total.Get, Math.Min(people.Get, 50));
        return shares.Max() - shares.Min() <= 1;
    }

    [Property]
    public bool FormatThenParseRoundTrips(NonNegativeInt cents) =>
        Core.ParseAmount(Core.FormatAmount(cents.Get)) == cents.Get;
}
