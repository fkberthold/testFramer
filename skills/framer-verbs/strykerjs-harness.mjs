// Loaded with --import into every node process of a mutate --tests harness
// run (testFramer-2fw.2). A harness test reaches the SUT the ways it does
// in the working repo: through FRAMER_SUT, as harness/run gives it, or by
// a relative path into ../../sut/. A mutation copy holds the SUT at its
// root, with no sut/ folder, and StrykerJS runs each test in a sandbox copy
// of it, with the sandbox as the working directory. So the SUT a test must
// load is the working directory: the copy's own path would load unmutated
// code, and every mutant would read survived. In smoke run cc-smoke-4 the
// per-merge preflight had no FRAMER_SUT, so a component test crashed at
// import, and an e2e test's import of ../../sut/index.js found no file.
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const here = process.cwd();
process.env.FRAMER_SUT = here;
process.env.FRAMER_TREE = here;
process.env.HARNESS_TREE = here;
process.env.HARNESS_DIR = path.join(here, 'harness');

// An import that lands under <here>/sut/ loads <here>/ instead, when the
// copy has no sut/ of its own. A file a test reads through fs by such a
// path isn't covered: it reads the copy's file through FRAMER_SUT instead.
if (!fs.existsSync(path.join(here, 'sut'))) {
  const from = pathToFileURL(path.join(here, 'sut')).href + '/';
  const to = pathToFileURL(here).href + '/';
  registerHooks({
    resolve(specifier, context, nextResolve) {
      if (/^(\.{1,2}\/|\/|file:)/.test(specifier)) {
        const url = specifier.startsWith('/') ? pathToFileURL(specifier).href : new URL(specifier, context.parentURL).href;
        if (url.startsWith(from)) return nextResolve(to + url.slice(from.length), context);
      }
      return nextResolve(specifier, context);
    },
  });
}
