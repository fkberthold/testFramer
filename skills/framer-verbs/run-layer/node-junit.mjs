// The JUnit reporter run-layer's node:test body loads (testFramer-2fw.4).
//
// node's own junit reporter (Node 22) names every case's class "test" and
// gives no file, so the trace could tell two tests of one name in a layer
// apart only by luck. This one writes each case with its file. classname
// is the file's path under HARNESS_TREE, dotted and without its extension,
// as pytest names a module: harness.unit.a.test for harness/unit/a.test.js.
// trace.py's junit_key_matches finds a case by that and its name, the name
// provenance.py reads from test('...'). file is the path under the tree
// (VERBS.md rule 2) and line the test's line.
//
// It writes only <testcase> elements, one a line. The body wraps them,
// since an --ids call runs node once per file. A describe block that
// passed is no case, its tests are. One that failed, as on a failed
// before hook, is a case, and so is a file that failed to load, so a
// failure never goes missing. A skipped or todo test is a skipped case.
import { relative, sep } from 'node:path';

const tree = process.env.HARNESS_TREE || process.cwd();

// XML 1.0 takes no control characters but tab and newline, and an
// assertion diff can hold colour codes.
const esc = (s) =>
  String(s ?? '')
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, '')
    .replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' })[c]);

export default async function* junit(source) {
  for await (const { type, data } of source) {
    if (type !== 'test:pass' && type !== 'test:fail') continue;
    const details = data.details ?? {};
    if (details.type === 'suite' && type === 'test:pass') continue;
    const file = data.file ? relative(tree, data.file).split(sep).join('/') : '';
    const classname = file ? file.replace(/\.[^./]+$/, '').replaceAll('/', '.') : 'test';
    const time = ((details.duration_ms ?? 0) / 1000).toFixed(6);
    let attrs = `name="${esc(data.name)}" classname="${esc(classname)}" time="${time}"`;
    if (file) attrs += ` file="${esc(file)}"`;
    if (data.line) attrs += ` line="${data.line}"`;
    if (data.skip !== undefined || data.todo !== undefined) {
      const why = data.skip ?? data.todo;
      const message = typeof why === 'string' ? why : data.skip !== undefined ? 'skip' : 'todo';
      yield `<testcase ${attrs}><skipped message="${esc(message)}"/></testcase>\n`;
    } else if (type === 'test:fail') {
      const err = details.error;
      const cause = err?.cause ?? err;
      const message = String(cause?.message ?? cause ?? 'failed');
      yield `<testcase ${attrs}><failure type="${esc(err?.failureType ?? 'failure')}" message="${esc(message.split('\n')[0])}">${esc(cause?.stack ?? message)}</failure></testcase>\n`;
    } else {
      yield `<testcase ${attrs}/>\n`;
    }
  }
}
