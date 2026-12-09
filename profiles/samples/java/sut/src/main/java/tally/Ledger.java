package tally;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import javax.sql.DataSource;

/** Stores each split in a SQL table. */
public final class Ledger {
  /** Thrown when the database can't be reached or refuses a write. */
  public static final class Unavailable extends RuntimeException {
    public Unavailable(Throwable cause) {
      super("ledger unavailable: " + cause.getMessage(), cause);
    }
  }

  private final DataSource db;

  public Ledger(DataSource db) {
    this.db = db;
  }

  public void createTable() {
    try (Connection c = db.getConnection();
        Statement s = c.createStatement()) {
      s.execute("CREATE TABLE IF NOT EXISTS splits (total BIGINT NOT NULL, people INT NOT NULL)");
    } catch (SQLException e) {
      throw new Unavailable(e);
    }
  }

  /** Records a split and returns how many are stored. */
  public long record(long totalCents, int people) {
    try (Connection c = db.getConnection();
        PreparedStatement insert = c.prepareStatement("INSERT INTO splits VALUES (?, ?)");
        Statement count = c.createStatement()) {
      insert.setLong(1, totalCents);
      insert.setInt(2, people);
      insert.executeUpdate();
      try (ResultSet rs = count.executeQuery("SELECT count(*) FROM splits")) {
        rs.next();
        return rs.getLong(1);
      }
    } catch (SQLException e) {
      throw new Unavailable(e);
    }
  }
}
