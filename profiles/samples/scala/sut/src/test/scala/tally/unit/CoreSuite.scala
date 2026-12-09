package tally.unit

import tally.Core

class CoreSuite extends munit.FunSuite:
  for (text, cents) <- Seq("12.34" -> 1234L, "12.3" -> 1230L, "12" -> 1200L, "0.05" -> 5L) do
    test(s"parses $text") {
      assertEquals(Core.parseAmount(text), cents)
    }

  for text <- Seq("", "abc", "1.234", "-1") do
    test(s"rejects '$text'") {
      intercept[IllegalArgumentException](Core.parseAmount(text))
    }

  test("formats cents") {
    assertEquals(Core.formatAmount(1205), "12.05")
  }

  test("leftover cents go first") {
    assertEquals(Core.split(1000, 3), Vector(334L, 333L, 333L))
  }
