package tally

import com.sun.net.httpserver.{HttpExchange, HttpServer}
import java.net.{InetSocketAddress, URLDecoder}
import java.nio.charset.StandardCharsets.UTF_8

/** HTTP API: GET /split?total=10.00&people=3 returns the shares as JSON. */
object Web:
  final case class Response(status: Int, body: String)

  /** Answers a /split query string. The split function is a parameter, so tests can make it fail. */
  def handle(query: String, split: (Long, Int) => Vector[Long] = Core.split): Response =
    val fields = Option(query).toSeq
      .flatMap(_.split("&"))
      .map(_.split("=", 2))
      .collect { case Array(k, v) => k -> URLDecoder.decode(v, UTF_8) }
      .toMap
    try
      (fields.get("total"), fields.get("people")) match
        case (Some(total), Some(people)) =>
          val shares = split(Core.parseAmount(total), people.toInt)
          Response(200, shares.map(s => "\"" + Core.formatAmount(s) + "\"").mkString("{\"shares\":[", ",", "]}"))
        case _ => Response(400, """{"error":"total and people are required"}""")
    catch
      case e: IllegalArgumentException => Response(400, s"""{"error":"${e.getMessage.replace('"', '\'')}"}""")
      case e: RuntimeException => Response(503, """{"error":"try again later"}""")

  /** Starts a server on the port. Port 0 picks a free one. */
  def start(port: Int): HttpServer =
    val server = HttpServer.create(InetSocketAddress("127.0.0.1", port), 0)
    server.createContext("/", serve)
    server.start()
    server

  private def serve(exchange: HttpExchange): Unit =
    val uri = exchange.getRequestURI
    val r =
      if uri.getPath == "/split" then handle(uri.getRawQuery)
      else Response(404, """{"error":"not found"}""")
    val payload = r.body.getBytes(UTF_8)
    exchange.getResponseHeaders.set("Content-Type", "application/json")
    exchange.sendResponseHeaders(r.status, payload.length)
    val body = exchange.getResponseBody
    try body.write(payload)
    finally body.close()
