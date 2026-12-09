package tally

import java.io.PrintStream

/** Command line: tally TOTAL PEOPLE prints each share. */
object Cli:
  def main(args: Array[String]): Unit = sys.exit(run(args.toSeq, System.out, System.err))

  /** Runs the command and returns its exit code. */
  def run(args: Seq[String], out: PrintStream, err: PrintStream): Int = args match
    case Seq(total, people) =>
      try
        val shares = Core.split(Core.parseAmount(total), people.toInt)
        out.println(shares.map(Core.formatAmount).mkString(" "))
        0
      catch
        case e: IllegalArgumentException =>
          err.println(s"tally: ${e.getMessage}")
          2
    case _ =>
      err.println("usage: tally <total> <people>")
      2
