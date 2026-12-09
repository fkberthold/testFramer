package tally.api;

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.contains;
import static org.hamcrest.Matchers.containsString;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import tally.Web;

class RestAssuredTest {
  static HttpServer server;
  static int port;

  @BeforeAll
  static void start() throws Exception {
    server = Web.start(0);
    port = server.getAddress().getPort();
  }

  @AfterAll
  static void stop() {
    server.stop(0);
  }

  @Test
  void splitsOverHttp() {
    given().port(port).queryParam("total", "10.00").queryParam("people", 3)
        .when().get("/split")
        .then().statusCode(200).body("shares", contains("3.34", "3.33", "3.33"));
  }

  @Test
  void badAmountIsABadRequest() {
    given().port(port).queryParam("total", "ten").queryParam("people", 3)
        .when().get("/split")
        .then().statusCode(400).body("error", containsString("not an amount"));
  }
}
