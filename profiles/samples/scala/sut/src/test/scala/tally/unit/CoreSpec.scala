package tally.unit

import org.scalatest.funsuite.AnyFunSuite
import tally.Core

class CoreSpec extends AnyFunSuite:
  test("zero people is rejected") {
    assertThrows[IllegalArgumentException](Core.split(1000, 0))
  }

  test("one person pays it all") {
    assert(Core.split(1234, 1) == Vector(1234L))
  }
