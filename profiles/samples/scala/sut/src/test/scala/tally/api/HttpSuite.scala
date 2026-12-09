package tally.api

import com.sun.net.httpserver.HttpServer
import sttp.client4.*
import tally.Web

class HttpSuite extends munit.FunSuite:
  private val server = FunFixture[HttpServer](_ => Web.start(0), _.stop(0))
  private val backend = DefaultSyncBackend()

  server.test("splits over HTTP") { s =>
    val port = s.getAddress.getPort
    val r = basicRequest.get(uri"http://127.0.0.1:$port/split?total=10.00&people=3").send(backend)
    assertEquals(r.code.code, 200)
    assertEquals(r.body, Right("""{"shares":["3.34","3.33","3.33"]}"""))
  }

  server.test("bad amount is a bad request") { s =>
    val port = s.getAddress.getPort
    val r = basicRequest.get(uri"http://127.0.0.1:$port/split?total=ten&people=3").send(backend)
    assertEquals(r.code.code, 400)
  }
