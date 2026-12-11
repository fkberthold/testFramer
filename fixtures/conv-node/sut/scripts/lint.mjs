// A stand-in linter: no var, no loose ==, and double quotes only.
// usage: node scripts/lint.mjs FILE_OR_DIR [...]
// Prints one path:line: problem per finding and exits 1 when it printed any.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

function files(path) {
  if (!statSync(path).isDirectory()) return [path];
  return readdirSync(path).flatMap((name) => files(join(path, name)));
}

let found = 0;
for (const path of process.argv.slice(2).flatMap(files)) {
  readFileSync(path, "utf8").split("\n").forEach((line, i) => {
    const problems = [];
    if (/\bvar\s/.test(line)) problems.push("var declaration");
    if (/[^=!]==[^=]/.test(line)) problems.push("loose ==");
    if (/'/.test(line.replace(/\/\/.*$/, ""))) problems.push("single quotes");
    for (const p of problems) {
      console.log(`${path}:${i + 1}: ${p}`);
      found += 1;
    }
  });
}
process.exit(found ? 1 : 0);
