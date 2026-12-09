package tally;

import static com.microsoft.playwright.assertions.PlaywrightAssertions.assertThat;

import com.microsoft.playwright.Browser;
import com.microsoft.playwright.Page;
import com.microsoft.playwright.Playwright;
import com.sun.net.httpserver.HttpServer;
import com.sun.net.httpserver.SimpleFileServer;
import java.net.InetSocketAddress;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;

/** Loads the local page in Chromium and splits a bill. */
class SplitPageTest {
  @Test
  void splitsABill() {
    Path site = Path.of("../site").toAbsolutePath().normalize();
    HttpServer server = SimpleFileServer.createFileServer(
        new InetSocketAddress("127.0.0.1", 0), site, SimpleFileServer.OutputLevel.NONE);
    server.start();
    try (Playwright playwright = Playwright.create();
        Browser browser = playwright.chromium().launch()) {
      Page page = browser.newPage();
      page.navigate("http://127.0.0.1:" + server.getAddress().getPort() + "/");
      assertThat(page).hasTitle("Tally");
      page.getByRole(com.microsoft.playwright.options.AriaRole.BUTTON,
          new Page.GetByRoleOptions().setName("Split")).click();
      assertThat(page.locator("#shares li")).hasText(new String[] {"3.34", "3.33", "3.33"});
    } finally {
      server.stop(0);
    }
  }
}
