package tally

/** Money parsing and splitting. All amounts are whole cents. */
object Core:
  private val Amount = """(\d+)(?:\.(\d{1,2}))?""".r

  /** Returns the cents in a string like "12.34". Throws IllegalArgumentException otherwise. */
  def parseAmount(text: String): Long = text match
    case Amount(dollars, cents) =>
      val c = Option(cents).getOrElse("").padTo(2, '0')
      dollars.toLong * 100 + c.toLong
    case _ => throw IllegalArgumentException(s"not an amount: $text")

  def formatAmount(cents: Long): String = f"${cents / 100}%d.${cents % 100}%02d"

  /** Splits a total into shares that differ by at most one cent. The leftover cents go to the
    * first shares, so the shares always add up to the total.
    */
  def split(totalCents: Long, people: Int): Vector[Long] =
    require(people >= 1, "people must be at least 1")
    val base = totalCents / people
    val extra = totalCents % people
    Vector.tabulate(people)(i => if i < extra then base + 1 else base)
