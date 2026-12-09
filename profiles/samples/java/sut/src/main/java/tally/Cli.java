package tally;

import java.io.PrintStream;
import java.util.Arrays;
import java.util.stream.Collectors;

/** Command line: tally TOTAL PEOPLE prints each share. */
public final class Cli {
  private Cli() {}

  public static void main(String[] args) {
    System.exit(run(args, System.out, System.err));
  }

  /** Runs the command and returns its exit code. */
  public static int run(String[] args, PrintStream out, PrintStream err) {
    if (args.length != 2) {
      err.println("usage: tally <total> <people>");
      return 2;
    }
    try {
      long[] shares = Core.split(Core.parseAmount(args[0]), Integer.parseInt(args[1]));
      out.println(Arrays.stream(shares).mapToObj(Core::formatAmount).collect(Collectors.joining(" ")));
      return 0;
    } catch (IllegalArgumentException e) {
      err.println("tally: " + e.getMessage());
      return 2;
    }
  }
}
