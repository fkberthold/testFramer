package tally;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Money parsing and splitting. All amounts are whole cents. */
public final class Core {
  private static final Pattern AMOUNT = Pattern.compile("(\\d+)(?:\\.(\\d{1,2}))?");

  private Core() {}

  /** Returns the cents in a string like "12.34". Throws IllegalArgumentException otherwise. */
  public static long parseAmount(String text) {
    Matcher m = AMOUNT.matcher(text);
    if (!m.matches()) {
      throw new IllegalArgumentException("not an amount: " + text);
    }
    String cents = m.group(2) == null ? "00" : (m.group(2) + "0").substring(0, 2);
    return Long.parseLong(m.group(1)) * 100 + Long.parseLong(cents);
  }

  public static String formatAmount(long cents) {
    return String.format("%d.%02d", cents / 100, cents % 100);
  }

  /**
   * Splits a total into shares that differ by at most one cent. The leftover cents go to the
   * first shares, so the shares always add up to the total.
   */
  public static long[] split(long totalCents, int people) {
    if (people < 1) {
      throw new IllegalArgumentException("people must be at least 1");
    }
    long base = totalCents / people;
    long extra = totalCents % people;
    long[] shares = new long[people];
    for (int i = 0; i < people; i++) {
      shares[i] = i < extra ? base + 1 : base;
    }
    return shares;
  }
}
