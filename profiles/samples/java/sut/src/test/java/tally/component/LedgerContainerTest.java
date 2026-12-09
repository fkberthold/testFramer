package tally.component;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;
import org.postgresql.ds.PGSimpleDataSource;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tally.Ledger;

@Testcontainers(disabledWithoutDocker = true)
class LedgerContainerTest {
  @Container static PostgreSQLContainer db = new PostgreSQLContainer("postgres:15-alpine");

  @Test
  void recordsSplits() {
    PGSimpleDataSource ds = new PGSimpleDataSource();
    ds.setUrl(db.getJdbcUrl());
    ds.setUser(db.getUsername());
    ds.setPassword(db.getPassword());
    Ledger ledger = new Ledger(ds);
    ledger.createTable();
    ledger.record(1000, 3);
    assertEquals(2, ledger.record(500, 2));
  }
}
