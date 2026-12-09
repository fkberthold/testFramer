package tally.component

import tally.Web

class HandleSuite extends munit.FunSuite:
  test("answers a query") {
    assertEquals(Web.handle("total=10&people=2"), Web.Response(200, """{"shares":["5.00","5.00"]}"""))
  }

  test("missing field is a bad request") {
    assertEquals(Web.handle("total=10").status, 400)
  }

  test("a failing collaborator gives 503") {
    val broken: (Long, Int) => Vector[Long] = (_, _) => throw IllegalStateException("store down")
    assertEquals(Web.handle("total=10&people=2", broken).status, 503)
  }
