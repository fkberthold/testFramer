ThisBuild / scalaVersion := "3.9.0"

lazy val root = (project in file("."))
  .settings(
    name := "tally",
    libraryDependencies ++= Seq(
      "org.scalameta" %% "munit" % "1.3.6" % Test,
      "org.scalameta" %% "munit-scalacheck" % "1.3.1" % Test,
      "org.scalatest" %% "scalatest" % "3.2.20" % Test,
      "com.softwaremill.sttp.client4" %% "core" % "4.1.3" % Test
    ),
    // The e2e suite starts the CLI with the test JVM's classpath.
    Test / fork := true
  )
