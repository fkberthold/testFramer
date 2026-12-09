package tally.unit;

import java.util.Arrays;
import org.jetbrains.jetCheck.Generator;
import org.jetbrains.jetCheck.PropertyChecker;
import org.junit.jupiter.api.Test;
import tally.Core;

// jetCheck runs inside a plain Jupiter test and throws PropertyFalsified with a
// shrunk input when a property fails.
class CorePropertiesJetCheckTest {
  record Bill(long total, int people) {}

  static final Generator<Bill> BILLS =
      Generator.zipWith(
          Generator.integers(0, 10_000_000),
          Generator.integers(1, 100),
          (total, people) -> new Bill(total, people));

  @Test
  void sharesAddUpToTotal() {
    PropertyChecker.forAll(
        BILLS, b -> Arrays.stream(Core.split(b.total(), b.people())).sum() == b.total());
  }

  @Test
  void sharesDifferByAtMostOneCent() {
    PropertyChecker.forAll(
        BILLS,
        b -> {
          long[] shares = Core.split(b.total(), b.people());
          return Arrays.stream(shares).max().getAsLong() - Arrays.stream(shares).min().getAsLong()
              <= 1;
        });
  }
}
