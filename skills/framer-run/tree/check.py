#!/usr/bin/env python3
"""Check Explore tree documents against schema.json, plus the rules a schema can't say.

usage: check.py FILE...

Each FILE is a coverage document from a connector, explore/tree.json, or a
group chunk. For tree.json it also checks each chunk the index names, from
the index's own directory. It prints one line per problem as
<file>: <where>: <problem>, then exits 1. A clean file prints one line of
counts, and the exit status is 0. Usage errors exit 2.

The schema check covers the subset of JSON Schema these schemas use:
type, const, enum, properties, required, additionalProperties,
patternProperties, items, minItems, maxItems, uniqueItems, minimum,
maximum, pattern, anyOf, oneOf and local $ref. Other keywords, such as
format, are skipped. It needs only the standard library, so it runs in a
working repo whatever the SUT's language.
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TYPES = {"object": dict, "array": list, "string": str, "boolean": bool, "null": type(None)}


def is_type(v, t):
    if t == "integer":
        return isinstance(v, int) and not isinstance(v, bool)
    if t == "number":
        return isinstance(v, (int, float)) and not isinstance(v, bool)
    return isinstance(v, TYPES[t])


class Schema:
    def __init__(self, path=os.path.join(HERE, "schema.json")):
        with open(path, encoding="utf-8") as f:
            self.root = json.load(f)

    def resolve(self, ref):
        if not ref.startswith("#/"):
            raise ValueError("only local refs: " + ref)
        node = self.root
        for part in ref[2:].split("/"):
            node = node[part]
        return node

    def errors(self, v, s, where="$"):
        """Problems with v against schema s, as (where, message), first ones first."""
        if "$ref" in s:
            return self.errors(v, self.resolve(s["$ref"]), where)
        out = []
        if "type" in s:
            ts = s["type"] if isinstance(s["type"], list) else [s["type"]]
            if not any(is_type(v, t) for t in ts):
                return [(where, "is %s, want %s" % (type(v).__name__, " or ".join(ts)))]
        if "const" in s and v != s["const"]:
            return [(where, "is %r, want %r" % (v, s["const"]))]
        if "enum" in s and v not in s["enum"]:
            return [(where, "is %r, want one of %s" % (v, ", ".join(map(repr, s["enum"]))))]
        for key in ("anyOf", "oneOf"):
            if key in s:
                fits = [opt for opt in s[key] if not self.errors(v, opt, where)]
                if key == "anyOf" and not fits or key == "oneOf" and len(fits) != 1:
                    if len(s[key]) and not fits:
                        # Report the branch that got furthest, so the message names the field.
                        best = min((self.errors(v, opt, where) for opt in s[key]), key=len)
                        if key == "oneOf" or len(best) <= 3:
                            return best
                    return [(where, "fits %d of the %s options, want %s" % (
                        len(fits), key, "1" if key == "oneOf" else "1 or more"))]
        if isinstance(v, (int, float)) and not isinstance(v, bool) and "minimum" in s and v < s["minimum"]:
            out.append((where, "is %s, below %s" % (v, s["minimum"])))
        if isinstance(v, (int, float)) and not isinstance(v, bool) and "maximum" in s and v > s["maximum"]:
            out.append((where, "is %s, above %s" % (v, s["maximum"])))
        if isinstance(v, str) and "pattern" in s and not re.search(s["pattern"], v):
            out.append((where, "%r doesn't match %s" % (v, s["pattern"])))
        if isinstance(v, list):
            if "minItems" in s and len(v) < s["minItems"]:
                out.append((where, "has %d items, want at least %d" % (len(v), s["minItems"])))
            if "maxItems" in s and len(v) > s["maxItems"]:
                out.append((where, "has %d items, want at most %d" % (len(v), s["maxItems"])))
            if s.get("uniqueItems") and len({json.dumps(x, sort_keys=True) for x in v}) != len(v):
                out.append((where, "repeats an item"))
            if "items" in s:
                for i, item in enumerate(v):
                    out += self.errors(item, s["items"], "%s[%d]" % (where, i))
        if isinstance(v, dict):
            props = s.get("properties", {})
            for k in s.get("required", []):
                if k not in v:
                    out.append((where, "has no %s" % k))
            pats = s.get("patternProperties", {})
            for k, item in v.items():
                sub = "%s.%s" % (where, k)
                if k in props:
                    out += self.errors(item, props[k], sub)
                    continue
                matched = [p for p in pats if re.search(p, k)]
                for p in matched:
                    out += self.errors(item, pats[p], sub)
                if matched:
                    continue
                extra = s.get("additionalProperties", True)
                if extra is False:
                    out.append((where, "has %r, which the schema doesn't name" % k))
                elif isinstance(extra, dict):
                    out += self.errors(item, extra, sub)
        return out


def pair_ok(c, where, out):
    if isinstance(c, list) and len(c) == 2 and all(isinstance(x, int) for x in c) and c[0] > c[1]:
        out.append((where, "covers %d of %d" % (c[0], c[1])))


def rules(doc):
    """The checks the schema can't express: counts, overlaps and unique names."""
    out = []
    kind = doc.get("kind")
    if kind == "coverage":
        groups = doc["project"]["groups"]
        ids = [g["id"] for g in groups]
        if len(ids) != len(set(ids)):
            out.append(("$.project.groups", "repeats a group id"))
        paths = []
        for gi, g in enumerate(groups):
            for fi, f in enumerate(g["files"]):
                w = "$.project.groups[%d].files[%d]" % (gi, fi)
                paths.append(f["path"])
                hit, miss = f["lines"]["hit"], f["lines"]["miss"]
                if hit is not None and set(hit) & set(miss):
                    out.append((w, "has lines both hit and missed: %s" % sorted(set(hit) & set(miss))[:5]))
                if hit is not None and f["totals"]["lines"] != [len(set(hit)), len(set(hit) | set(miss))]:
                    out.append((w, "totals.lines %s doesn't match its %d hit and %d missed lines" % (
                        f["totals"]["lines"], len(set(hit)), len(set(miss)))))
                pair_ok(f["totals"]["lines"], w + ".totals.lines", out)
                pair_ok(f["totals"]["branches"], w + ".totals.branches", out)
                for k, b in f["branches"].items():
                    if b["covered"] > b["total"]:
                        out.append((w + ".branches." + k, "covers %d of %d" % (b["covered"], b["total"])))
                for ni, fn in enumerate(f["functions"]):
                    if fn["end"] < fn["line"]:
                        out.append(("%s.functions[%d]" % (w, ni), "ends at %d before it starts at %d" % (fn["end"], fn["line"])))
                    pair_ok(fn["lines"], "%s.functions[%d].lines" % (w, ni), out)
        if len(paths) != len(set(paths)):
            out.append(("$.project.groups", "names a file in more than one group"))
    elif kind == "index":
        groups = doc["project"]["groups"]
        if len({g["id"] for g in groups}) != len(groups):
            out.append(("$.project.groups", "repeats a group id"))
        keys = [f["key"] for g in groups for f in g["files"]]
        if len(keys) != len(set(keys)):
            out.append(("$.project.groups", "repeats a file key, so a deep link can't pick one file"))
        tkeys = [t["key"] for t in doc["tests"]]
        if len(tkeys) != len(set(tkeys)):
            out.append(("$.tests", "repeats a test key"))
        for gi, g in enumerate(groups):
            for side in ("before", "harness", "after"):
                tot = g["totals"]["lines"][side]
                parts = [f["totals"]["lines"][side] for f in g["files"]]
                if tot is not None and all(p is not None for p in parts) and parts:
                    if tot != [sum(p[0] for p in parts), sum(p[1] for p in parts)]:
                        out.append(("$.project.groups[%d].totals.lines.%s" % (gi, side), "isn't the sum of its files"))
    elif kind == "group":
        for fi, f in enumerate(doc["files"]):
            w = "$.files[%d]" % fi
            for side, c in f["coverage"].items():
                if c and c["lines"]["hit"] is not None and set(c["lines"]["hit"]) & set(c["lines"]["miss"]):
                    out.append(("%s.coverage.%s" % (w, side), "has lines both hit and missed"))
            ids = [m["id"] for m in f["mutants"]]
            if len(ids) != len(set(ids)):
                out.append((w + ".mutants", "repeats a mutant id"))
            for ni, fn in enumerate(f["functions"]):
                if fn["outline"] is None:
                    continue
                pinned = list(fn["outline"]["mutants"])
                stack = [("%s.functions[%d].outline" % (w, ni), d) for d in fn["outline"]["decisions"]]
                while stack:
                    where, d = stack.pop()
                    pinned += d["mutants"]
                    if not d["line"] <= d["head"] <= d["end"]:
                        out.append((where, "has head %d outside lines %d-%d" % (d["head"], d["line"], d["end"])))
                    for a in d["arms"]:
                        pinned += a["mutants"]
                        if a["end"] < a["line"]:
                            out.append((where, "has an arm that ends at %d before it starts at %d" % (a["end"], a["line"])))
                        stack += [(where, c) for c in a["decisions"]]
                unknown = sorted(set(pinned) - set(ids))
                if unknown:
                    out.append(("%s.functions[%d].outline" % (w, ni), "pins mutants the file doesn't hold: %s" % unknown[:5]))
                if len(pinned) != len(set(pinned)):
                    out.append(("%s.functions[%d].outline" % (w, ni), "pins a mutant twice"))
    return out


def check(path, schema, seen=None):
    """Problems in one file, and in the chunks an index names. Returns (problems, summary)."""
    try:
        with open(path, encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError) as e:
        return [(path, "$", "can't read it as JSON: %s" % e)], None
    probs = [(path, w, m) for w, m in schema.errors(doc, schema.root)]
    if probs:
        return probs[:40], None
    probs = [(path, w, m) for w, m in rules(doc)]
    kind = doc["kind"]
    if kind == "coverage":
        n = sum(len(g["files"]) for g in doc["project"]["groups"])
        summary = "coverage (%s): %d groups, %d files" % (doc["format"], len(doc["project"]["groups"]), n)
    elif kind == "index":
        d = os.path.dirname(os.path.abspath(path))
        nchunk = 0
        for gi, g in enumerate(doc["project"]["groups"]):
            cp = os.path.join(d, g["chunk"])
            if not os.path.isfile(cp):
                probs.append((path, "$.project.groups[%d].chunk" % gi, "names %s, which isn't there" % g["chunk"]))
                continue
            sub, _ = check(cp, schema)
            probs += sub
            nchunk += 1
            try:
                with open(cp, encoding="utf-8") as f:
                    chunk = json.load(f)
                if chunk.get("group") != g["id"]:
                    probs.append((cp, "$.group", "is %r, but the index files it under %r" % (chunk.get("group"), g["id"])))
                if [x.get("path") for x in chunk.get("files", [])] != [x["path"] for x in g["files"]]:
                    probs.append((cp, "$.files", "doesn't list the same files as its group in the index"))
            except (OSError, ValueError):
                pass
        summary = "index: %d groups, %d files, %d tests, %d chunks checked" % (
            len(doc["project"]["groups"]), sum(len(g["files"]) for g in doc["project"]["groups"]),
            len(doc["tests"]), nchunk)
    else:
        summary = "group %r: %d files, %d mutants" % (doc["group"], len(doc["files"]),
                                                      sum(len(f["mutants"]) for f in doc["files"]))
    return probs, summary


def main(argv):
    if len(argv) < 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    schema = Schema()
    bad = 0
    for p in argv[1:]:
        probs, summary = check(p, schema)
        for f, w, m in probs:
            print("%s: %s: %s" % (f, w, m))
        if probs:
            bad += 1
        else:
            print("%s: ok, %s" % (p, summary))
    if bad:
        print("check.py: %d of %d files have problems" % (bad, len(argv) - 1))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
