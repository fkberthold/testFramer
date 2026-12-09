// prewarm.sh's sut stage copies this into a copy of an sbt SUT, so the
// plugins the scala profile adds on the day resolve for the SUT's own Scala.
// Keep the versions in step with profiles/scala.md.
addSbtPlugin("org.scoverage" % "sbt-scoverage" % "2.4.4")
addSbtPlugin("io.stryker-mutator" % "sbt-stryker4s" % "1.1.1")
