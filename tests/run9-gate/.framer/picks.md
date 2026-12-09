# Picks (run 9, the two the beads name)

## intent-doc-2
Kind: intent
Q: Should chat file names made by safe_name keep dots?
Terms: safe_name turns a chat name into a file name. NFKC is a Unicode normalization.
Doc: "str: The sanitized string with only alphanumerics, underscores, or hyphens." (sut/Whatsapp_Chat_Exporter/utility.py:866)
Code: `safe_chars = [char for char in normalized_text if char.isalnum() or char in "-_ ."]` (sut/Whatsapp_Chat_Exporter/utility.py:871) keeps dots and turns spaces into hyphens.
Intent: low. Only the docstring states it. The --fix-dot-files flag (sut/README.md:275) suggests dots in names were expected.
Options: doc, code, ask
If doc: tests assert no "." in the output. A user sees names without dots. Risk: fails today.
If code: tests assert safe_name("a.b c/d") is 'a.b-cd'. A user sees dots kept. Risk: a trailing dot breaks FAT file systems unless --fix-dot-files is given.
If ask: no test asserts either side. A user sees no change. Risk: file naming goes unpinned until Frank asks.
Evidence: ran `python3 -I -c 'from Whatsapp_Chat_Exporter.utility import safe_name; print(repr(safe_name("a.b c/d")))'`: "'a.b-cd'" (.framer/logs/docs/conf-safe.log)
Rec: code [claude]
Why: The --fix-dot-files flag exists because dots get through, so keeping them looks deliberate. The docstring looks stale.
Unanswered: it stays open, and no test asserts either side.
Pick: code [frank]

## intent-doc-3
Kind: intent
Q: When a user gives --split 1.5 with no unit, what should happen?
Terms: --split (also --size) caps the size of each output file. KeyError is a Python crash from a missing dictionary key. ValueError is what validate_args catches to print a clean usage error.
Doc: "Raises: ValueError: If the input string is invalid." (sut/Whatsapp_Chat_Exporter/utility.py:105-106)
Code: `unit = ''.join(filter(str.isalpha, size_str)).strip()` and `return int(float(number) * SIZE_UNITS[unit])` (sut/Whatsapp_Chat_Exporter/utility.py:125-126) look up an empty unit and crash.
Intent: medium. The Raises section names ValueError and __main__.py:347-351 catches only ValueError.
Options: doc, code, ask
If doc: tests assert readable_to_bytes("1.5") raises ValueError, or returns 1 byte. A user sees the --split usage error. Risk: fails today.
If code: tests assert KeyError. A user sees a traceback. Risk: locks in a crash.
If ask: no test asserts either side. A user sees no change. Risk: the --split crash goes untested until Frank asks.
Evidence: ran `python3 -I -c 'from Whatsapp_Chat_Exporter.utility import readable_to_bytes as r; print(r("1MB")); print(r("1.5"))'`: "1048576" then "KeyError: ''" (.framer/logs/docs/conf-size.log)
Rec: doc [claude]
Why: A crash is never the stated contract. The caller expects ValueError.
Unanswered: it stays open, and no test asserts either side.
Pick: doc [frank]

