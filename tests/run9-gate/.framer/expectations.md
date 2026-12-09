# Expectations (run 9, the entries the four beads cite)

### doc-2 (rank 2) [claude]
Claim: safe_name returns a string with only alphanumerics, underscores or hyphens.
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:854
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: low, the docstring Returns line states it (specific: medium)
Conflict: sut/Whatsapp_Chat_Exporter/utility.py:871 also keeps "." so safe_name("a.b c/d") returned 'a.b-cd' (.framer/logs/docs/conf-safe.log) [claude]

### doc-3 (rank 2) [claude]
Claim: readable_to_bytes raises ValueError on an invalid size string, and --split then reports "The value for --split must be pure bytes or use a proper unit".
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:96
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: medium, the Raises section names it (specific: high) and __main__.py:347-351 relies on it
Conflict: sut/Whatsapp_Chat_Exporter/utility.py:124-126 accepts "1.5" through the regex, then looks up unit '' and raised KeyError: '' (.framer/logs/docs/conf-size.log) [claude]

### doc-4 (rank 2) [claude]
Claim: an Android export whose contact database holds no names warns the user to try --enrich-from-vcards.
Source: sut/README.md:51-55
Message: sut/Whatsapp_Chat_Exporter/android_handler.py:44 logging warning "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google"
Layer: component
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Confidence: medium, the README gives the advice for an unpopulated contact database

### inv-1 (rank 3) [claude]
Claim: readable_to_bytes of a plain digit string returns that integer, and "1MB" returns 1048576.
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:96 and the --split help "Maximum (rough) size ... in bytes" (sut/README.md:201-202)
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: medium, follows from doc-3 and the help text

