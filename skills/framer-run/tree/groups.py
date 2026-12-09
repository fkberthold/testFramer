"""Language rules for the tree's middle level: which group a file sits in.

group_of(path, read) returns (lang, name, kind). path is relative to the SUT
root. read(path) returns a file's text from the SUT root, or None. A
connector whose report names packages passes them in and skips this. Every
rule falls back to the file's directory.
"""
import os
import re

LANGS = {
    "py": "python", "pyi": "python",
    "js": "javascript", "jsx": "javascript", "mjs": "javascript", "cjs": "javascript",
    "ts": "typescript", "tsx": "typescript", "mts": "typescript", "cts": "typescript",
    "java": "java", "kt": "kotlin", "kts": "kotlin", "scala": "scala", "groovy": "groovy",
    "go": "go", "cs": "csharp", "fs": "fsharp", "vb": "vbnet",
    "rs": "rust", "c": "c", "h": "c", "cc": "cpp", "cpp": "cpp", "cxx": "cpp", "hpp": "cpp",
    "rb": "ruby", "php": "php", "swift": "swift", "sh": "shell",
}
JVM = {"java", "kotlin", "scala", "groovy"}
JS = {"javascript", "typescript"}
DOTNET = {"csharp", "fsharp", "vbnet"}

JVM_PACKAGE = re.compile(r"^\s*package\s+([\w.]+)", re.M)
NAMESPACE = re.compile(r"^\s*namespace\s+([\w.]+)", re.M)
SRC_ROOTS = ("src/main/java/", "src/main/kotlin/", "src/main/scala/", "src/test/java/", "src/")


def lang_of(path):
    return LANGS.get(path.rsplit(".", 1)[-1].lower() if "." in os.path.basename(path) else "", "other")


def directory(path):
    return os.path.dirname(path) or "."


def nearest(path, read, match):
    """The nearest ancestor dir of path, below the SUT root, holding a file match(name) picks out."""
    d = os.path.dirname(path)
    while d:
        for name in sorted(read.listdir(d)) if hasattr(read, "listdir") else []:
            if match(name):
                return d, name
        d = os.path.dirname(d)
    return None, None


def group_of(path, read=None):
    """(lang, group name, group kind) for a file path relative to the SUT root."""
    lang = lang_of(path)
    text = read(path) if read else None
    d = directory(path)
    if lang == "python":
        # A package is the dotted path of the file's dir, less a src/ layout root.
        rel = d[4:] if d.startswith("src/") else ("." if d == "src" else d)
        return lang, rel.replace("/", ".") if rel != "." else ".", "package" if rel != "." else "directory"
    if lang in JVM:
        m = JVM_PACKAGE.search(text or "")
        if m:
            return lang, m.group(1), "package"
        rel = d + "/"
        for root in SRC_ROOTS:
            if rel.startswith(root):
                rel = rel[len(root):]
                break
        rel = rel.rstrip("/")
        return lang, rel.replace("/", ".") if rel else ".", "package" if rel else "directory"
    if lang == "go":
        return lang, d, "package"
    if lang in JS and read is not None:
        pd, name = nearest(path, read, lambda n: n == "package.json")
        if pd:
            import json
            try:
                pkg = json.loads(read(os.path.join(pd, name)) or "{}")
            except ValueError:
                pkg = {}
            if isinstance(pkg, dict) and isinstance(pkg.get("name"), str) and pkg["name"]:
                return lang, pkg["name"], "workspace"
        return lang, d, "directory"
    if lang in DOTNET:
        if read is not None:
            pd, name = nearest(path, read, lambda n: n.endswith((".csproj", ".fsproj", ".vbproj")))
            if pd:
                return lang, os.path.splitext(name)[0], "project"
        m = NAMESPACE.search(text or "")
        if m:
            return lang, m.group(1), "namespace"
    return lang, d, "directory"


class Reader:
    """read(path) and listdir(dir) under one root, for group_of. Missing reads give None and []."""

    def __init__(self, root):
        self.root = os.path.abspath(root) if root else None

    def __call__(self, path):
        if not self.root or os.path.isabs(path):
            return None
        try:
            with open(os.path.join(self.root, path), encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return None

    def listdir(self, d):
        if not self.root:
            return []
        try:
            return os.listdir(os.path.join(self.root, d))
        except OSError:
            return []
