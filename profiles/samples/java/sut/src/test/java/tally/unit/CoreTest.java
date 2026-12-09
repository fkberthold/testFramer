package tally.unit;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import tally.Core;

class CoreTest {
  @ParameterizedTest
  @CsvSource({"12.34, 1234", "12.3, 1230", "12, 1200", "0.05, 5"})
  void parsesAmounts(String text, long cents) {
    assertEquals(cents, Core.parseAmount(text));
  }

  @ParameterizedTest
  @ValueSource(strings = {"", "abc", "1.234", "-1"})
  void rejectsNonAmounts(String text) {
    assertThrows(IllegalArgumentException.class, () -> Core.parseAmount(text));
  }

  @Test
  void formatsCents() {
    assertEquals("12.05", Core.formatAmount(1205));
  }

  @Test
  void leftoverCentsGoFirst() {
    assertArrayEquals(new long[] {334, 333, 333}, Core.split(1000, 3));
  }

  @Test
  void rejectsZeroPeople() {
    assertThrows(IllegalArgumentException.class, () -> Core.split(1000, 0));
  }
}
