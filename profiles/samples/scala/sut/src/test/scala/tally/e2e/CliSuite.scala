package tally.e2e

import java.nio.file.Paths
import scala.sys.process.*

/** Starts the CLI as its own JVM, the way a user would run it. Needs Test / fork := true in sbt,
  * so java.class.path holds the test classpath.
  */
class CliSuite extends munit.FunSuite:
  private def tally(args: String*): (Int, String) =
    val java = Paths.get(System.getProperty("java.home"), "bin", "java").toString
    val cmd = Seq(java, "-cp", System.getProperty("java.class.path"), "tally.Cli") ++ args
    val out = StringBuilder()
    val code = cmd.!(ProcessLogger(line => out.append(line), _ => ()))
    (code, out.toString.trim)

  test("prints shares") {
    assertEquals(tally("10.00", "3"), (0, "3.34 3.33 3.33"))
  }

  test("bad input exits 2") {
    assertEquals(tally("ten", "3")._1, 2)
  }
