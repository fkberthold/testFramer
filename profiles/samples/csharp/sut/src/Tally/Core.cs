using System.Globalization;
using System.Text.RegularExpressions;

namespace Tally;

/// <summary>Money parsing and splitting. All amounts are whole cents.</summary>
public static partial class Core
{
    [GeneratedRegex(@"^(\d+)(?:\.(\d{1,2}))?$")]
    private static partial Regex Amount();

    /// <summary>Returns the cents in a string like "12.34".</summary>
    public static long ParseAmount(string text)
    {
        var match = Amount().Match(text);
        if (!match.Success)
        {
            throw new FormatException($"not an amount: '{text}'");
        }
        var dollars = long.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
        var cents = match.Groups[2].Success ? match.Groups[2].Value.PadRight(2, '0') : "00";
        return dollars * 100 + long.Parse(cents, CultureInfo.InvariantCulture);
    }

    public static string FormatAmount(long cents) =>
        $"{cents / 100}.{cents % 100:D2}";

    /// <summary>
    /// Splits a total into shares that differ by at most one cent. The
    /// leftover cents go to the first shares, so the shares add up to the total.
    /// </summary>
    public static long[] Split(long totalCents, int people)
    {
        if (people < 1)
        {
            throw new ArgumentOutOfRangeException(nameof(people), "people must be at least 1");
        }
        var baseShare = totalCents / people;
        var extra = totalCents % people;
        return Enumerable.Range(0, people).Select(i => i < extra ? baseShare + 1 : baseShare).ToArray();
    }
}
