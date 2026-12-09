STATUS: done
UPDATED: 19:53
LINE: STAKES: none from Frank yet. Then Android message extraction and HTML/JSON rendering of a user's chat history, where silent loss or misattribution of messages is the top risk [claude]
RISK: sut/Whatsapp_Chat_Exporter/android_handler.py, sut/Whatsapp_Chat_Exporter/data_model.py, sut/Whatsapp_Chat_Exporter/utility.py, sut/Whatsapp_Chat_Exporter/android_crypt.py
---
Purpose: "A customizable Android and iOS/iPadOS Whatsapp database parser that will give you the history of your Whatsapp conversations in HTML and JSON." Source: sut/README.md, line 8. [claude]

No money, auth or server. The value is the user's own chat history, often the only copy once they uninstall WhatsApp (README tip). Personal data throughout. [claude]

Ranked areas [claude]:
1. Message extraction and export. sut/Whatsapp_Chat_Exporter/android_handler.py, ios_handler.py, data_model.py, utility.py (rendering, get_chat_condition, determine_metadata). Breaks: messages dropped, wrong sender, wrong timestamps or day breaks, chats filtered out. Who notices: the end user, often too late, after the phone is gone. Cost: lost or false record of private history, possibly used as evidence. Hotspots: data_model.py and utility.py each 7 fixes, android_handler.py 2 fixes and 4 recent changes.
2. Backup decryption. sut/Whatsapp_Chat_Exporter/android_crypt.py (decrypt_backup, crypt12/14/15, offset brute force with a thread pool). Breaks: no export at all, or a wrong decrypted DB written. Loud failure mostly, so lower than silent loss. 3 changes, 2 recent.
3. Incremental merge. sut/Whatsapp_Chat_Exporter/utility.py IncrementalMerger (merges JSON, overwrites target files and copies media). Breaks: an earlier export gets overwritten or messages lost on merge. This is the only path that rewrites existing user files.
4. CLI orchestration. sut/Whatsapp_Chat_Exporter/__main__.py. Rank 1 by churn (71) and 7 fixes, 67 untested changes. Option wiring bugs send output to the wrong place or skip steps.

Side effects outside the system: check_update in utility.py makes a network call. Media copy and shutil use in android_handler.py and ios_media_handler.py write to disk. [claude]

Proposed happy path [claude]: run wtsexporter -a on a small fixture Android msgstore.db with wa.db and a media folder, then assert that the JSON and HTML output hold every message per chat with the right sender, text, timestamp and media link. Frank decides.

Holes: android_handler.py, no test file names android or handler (test_exporter.py has 3 tests only).
Holes: ios_handler.py and ios_media_handler.py, no test file names ios.
Holes: android_crypt.py, no test file names crypt or decrypt.
Holes: data_model.py, no test file names data_model.
Seen tests: test_utility.py 43, test_incremental_merge.py 4, test_vcards_contacts.py 4, test_exporter.py 3.
