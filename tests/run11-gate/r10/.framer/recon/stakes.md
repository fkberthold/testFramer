STATUS: done
UPDATED: 10:42
LINE: STAKES: none from Frank yet. Then Android message parsing into HTML/JSON, with silent message loss [claude]
RISK: sut/Whatsapp_Chat_Exporter/android_handler.py, sut/Whatsapp_Chat_Exporter/data_model.py, sut/Whatsapp_Chat_Exporter/utility.py, sut/Whatsapp_Chat_Exporter/__main__.py
---
Purpose: "A customizable Android and iOS/iPadOS Whatsapp database parser that will give you the history of your Whatsapp conversations in HTML and JSON." Source: sut/README.md line 8. [claude]

STAKES: none from Frank yet.

Value here is a person's chat history, often irreplaceable (README warns users before deleting WhatsApp). The worst failure is silent: the export looks fine but drops or garbles messages, media or senders. Users notice late, maybe after the phone is gone. [claude]

Ranked areas [claude]
1. Android parsing: sut/Whatsapp_Chat_Exporter/android_handler.py (2 fixes, churn 22, recent 4) into sut/Whatsapp_Chat_Exporter/data_model.py (7 fixes). Breaks: missing or misattributed messages, wrong timestamps, lost media links. Who: every Android user. Cost: lost history, private data shown under the wrong contact.
2. Output and merge: sut/Whatsapp_Chat_Exporter/utility.py (7 fixes, churn 40). Holds JSON import, IncrementalMerger (line 259) and HTML rendering helpers. Breaks: merge overwrites or drops newer messages in the target export. Cost: corrupts an existing archive.
3. CLI orchestration: sut/Whatsapp_Chat_Exporter/__main__.py (7 fixes, churn 71, top hotspot). Option wiring, and shutil.move of the media folder into output (line 608). Breaks: wrong mode, media moved out of the user's source dir. Cost: data moved or lost on disk.
4. iOS parsing: sut/Whatsapp_Chat_Exporter/ios_handler.py, ios_media_handler.py. Same blast as 1 for iOS users.
5. Decryption: sut/Whatsapp_Chat_Exporter/android_crypt.py (crypt12/14/15 backups). Fails loudly mostly, so lower blast. Key handling is sensitive.

Personal data everywhere: messages, phone numbers, vCards (vcards_contacts.py). No network side effects beyond check_update. No server, no cron, no concurrency. [claude]

Holes: android_handler, no test file names android_handler or android parsing
Holes: ios_handler, no test file names ios
Holes: android_crypt, no test names decrypt or crypt
Seen tests: test_exporter.py, test_incremental_merge.py, test_utility.py, test_vcards_contacts.py, test_brazilian_number_processing.py, test_nuitka_binary.py

Proposed happy path [claude]: run wtsexporter -a on a small fixture Android msgstore.db with wa.db and a media folder. Assert the output has one HTML page per chat, result.json holds every message with the right sender, timestamp and text, and media links resolve. Frank decides.
