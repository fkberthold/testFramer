package tally.component;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;
import tally.Web;

class HandleTest {
  @Test
  void answersAQuery() {
    assertEquals(new Web.Response(200, "{\"shares\":[\"5.00\",\"5.00\"]}"), Web.handle("total=10&people=2"));
  }

  @Test
  void missingFieldIsABadRequest() {
    assertEquals(400, Web.handle("total=10").status());
  }
}
