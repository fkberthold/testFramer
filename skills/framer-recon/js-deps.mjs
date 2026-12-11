// The resolve hook js-deps.sh puts on NODE_OPTIONS (testFramer-6w8.22).
//
// ESM ignores NODE_PATH, so a bare import in a harness test, such as
// 'fast-check', finds only the node_modules folders above the test file. A
// copy of the SUT or a worktree has none with the harness's own packages.
// When a bare import fails, this tries it again from each folder that
// FRAMER_JS_DEPS lists, in order.
//
// Each retry starts inside the folder's node_modules, never at its
// package.json. From a package.json, Node resolves the package's own name to
// itself, so a worktree test that imported the SUT by name loaded main's code.
//
// module.registerHooks came in Node 22.15 and 23.5. Older Node gets no hook.
import module from 'node:module';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const parents = (process.env.FRAMER_JS_DEPS || '')
  .split(':')
  .filter(Boolean)
  .map((dir) => pathToFileURL(join(dir, 'node_modules', 'package.json')).href);

// Not relative, absolute, a URL or a package import such as '#x'.
const bare = (specifier) => !/^([./#]|[a-z][a-z\d+.-]*:)/i.test(specifier);

if (parents.length && typeof module.registerHooks === 'function') {
  module.registerHooks({
    resolve(specifier, context, nextResolve) {
      try {
        return nextResolve(specifier, context);
      } catch (err) {
        if (err?.code !== 'ERR_MODULE_NOT_FOUND' || !bare(specifier)) throw err;
        for (const parentURL of parents) {
          try {
            return nextResolve(specifier, { ...context, parentURL });
          } catch {
            // Not in this folder either.
          }
        }
        throw err;
      }
    },
  });
}
