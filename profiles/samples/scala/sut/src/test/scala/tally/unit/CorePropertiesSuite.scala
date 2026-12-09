package tally.unit

import munit.ScalaCheckSuite
import org.scalacheck.Gen
import org.scalacheck.Prop.forAll
import tally.Core

class CorePropertiesSuite extends ScalaCheckSuite:
  private val totals = Gen.chooseNum(0L, 10_000_000L)
  private val people = Gen.chooseNum(1, 100)

  property("shares add up to the total") {
    forAll(totals, people)((t, p) => Core.split(t, p).sum == t)
  }

  property("shares differ by at most one cent") {
    forAll(totals, people)((t, p) => Core.split(t, p).max - Core.split(t, p).min <= 1)
  }
