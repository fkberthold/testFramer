package tally.component;

import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.sql.SQLException;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;
import tally.Ledger;

class LedgerFaultTest {
  @Test
  void lostDatabaseIsReported() throws SQLException {
    DataSource db = mock(DataSource.class);
    when(db.getConnection()).thenThrow(new SQLException("connection refused"));
    assertThrows(Ledger.Unavailable.class, () -> new Ledger(db).record(1000, 2));
  }
}
