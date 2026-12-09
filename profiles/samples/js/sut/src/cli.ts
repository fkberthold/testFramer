// Command line: tally <total> <people> prints each share.

import { pathToFileURL } from "node:url";
import { formatAmount, parseAmount, split } from "./core.ts";

export function main(args: string[], out = console.log, err = console.error): number {
  if (args.length !== 2) {
    err("usage: tally <total> <people>");
    return 2;
  }
  try {
    const shares = split(parseAmount(args[0]), Number(args[1]));
    out(shares.map(formatAmount).join(" "));
    return 0;
  } catch (e) {
    err(`tally: ${(e as Error).message}`);
    return 2;
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  process.exitCode = main(process.argv.slice(2));
}
