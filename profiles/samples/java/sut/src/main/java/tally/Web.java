package tally;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.stream.Collectors;

/** HTTP API: GET /split?total=10.00&people=3 returns the shares as JSON. */
public final class Web {
  private Web() {}

  /** A status code and a JSON body. */
  public record Response(int status, String body) {}

  /** Answers a /split query string. */
  public static Response handle(String query) {
    Map<String, String> fields = new HashMap<>();
    if (query != null) {
      for (String pair : query.split("&")) {
        String[] kv = pair.split("=", 2);
        if (kv.length == 2) {
          fields.put(kv[0], URLDecoder.decode(kv[1], StandardCharsets.UTF_8));
        }
      }
    }
    try {
      String total = fields.get("total");
      String people = fields.get("people");
      if (total == null || people == null) {
        throw new IllegalArgumentException("total and people are required");
      }
      long[] shares = Core.split(Core.parseAmount(total), Integer.parseInt(people));
      String list =
          Arrays.stream(shares)
              .mapToObj(s -> "\"" + Core.formatAmount(s) + "\"")
              .collect(Collectors.joining(","));
      return new Response(200, "{\"shares\":[" + list + "]}");
    } catch (IllegalArgumentException e) {
      return new Response(400, "{\"error\":\"" + e.getMessage().replace("\"", "'") + "\"}");
    }
  }

  /** Starts a server on the port. Port 0 picks a free one. */
  public static HttpServer start(int port) throws IOException {
    HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
    server.createContext("/", Web::serve);
    server.start();
    return server;
  }

  private static void serve(HttpExchange exchange) throws IOException {
    Response r =
        exchange.getRequestURI().getPath().equals("/split")
            ? handle(exchange.getRequestURI().getRawQuery())
            : new Response(404, "{\"error\":\"not found\"}");
    byte[] payload = r.body().getBytes(StandardCharsets.UTF_8);
    exchange.getResponseHeaders().set("Content-Type", "application/json");
    exchange.sendResponseHeaders(r.status(), payload.length);
    try (OutputStream body = exchange.getResponseBody()) {
      body.write(payload);
    }
  }

  public static void main(String[] args) throws IOException {
    HttpServer server = start(args.length > 0 ? Integer.parseInt(args[0]) : 8080);
    System.out.println("listening on " + server.getAddress().getPort());
  }
}
