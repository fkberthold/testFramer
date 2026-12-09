package tally.unit;

import io.vavr.test.Arbitrary;
import io.vavr.test.Gen;
import io.vavr.test.Property;
import java.util.Arrays;
import org.junit.jupiter.api.Test;
import tally.Core;

// Vavr Test runs inside a plain Jupiter test. assertIsSatisfied throws with the
// first failing input, unshrunk.
class CorePropertiesVavrTest {
  static final Arbitrary<Integer> TOTALS = Gen.choose(0, 10_000_000).arbitrary();
  static final Arbitrary<Integer> PEOPLE = Gen.choose(1, 100).arbitrary();

  @Test
  void sharesAddUpToTotal() {
    Property.def("shares add up to the total")
        .forAll(TOTALS, PEOPLE)
        .suchThat((total, people) -> Arrays.stream(Core.split(total, people)).sum() == total)
        .check()
        .assertIsSatisfied();
  }

  @Test
  void sharesDifferByAtMostOneCent() {
    Property.def("shares differ by at most one cent")
        .forAll(TOTALS, PEOPLE)
        .suchThat(
            (total, people) -> {
              long[] shares = Core.split(total, people);
              return Arrays.stream(shares).max().getAsLong()
                      - Arrays.stream(shares).min().getAsLong()
                  <= 1;
            })
        .check()
        .assertIsSatisfied();
  }
}
