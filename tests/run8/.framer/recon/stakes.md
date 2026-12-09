STATUS: done
UPDATED: 12:02
LINE: STAKES: [frank] no stakes given yet (.framer/stakes.md is empty). Then silent loss or corruption of a user's only chat history during Robot export, decryption and incremental merge [claude]
RISK: sut/chat_exporter/robot_handler.py, sut/chat_exporter/utility.py, sut/chat_exporter/__main__.py, sut/chat_exporter/robot_crypt.py
---
Frank: .framer/stakes.md has no lines yet.

Purpose [claude]: "A customizable Robot and HandOS/SlateOS Messenger database parser that will give you the history of your Messenger conversations in HTML and JSON." Source: sut/README.md, first paragraph.

No money, auth or server. The value is the user's personal chat history. It is often irreplaceable, because the README tells users to back up before deleting Messenger. Failure is usually silent: missing messages, wrong senders or timestamps, lost media. The user notices months later, when the phone is gone.

Ranked areas [claude]:
1. Message extraction from the Robot msgstore (sut/chat_exporter/robot_handler.py). It has legacy and new schema cursors, filters by date, chat and empty, group sender, replies. A wrong query drops or misattributes messages with no error. Hotspots: 2 fixes, churn 22, recent 4.
2. Incremental merge (sut/chat_exporter/utility.py, IncrementalMerger and incremental_merge, line 259 to 482). It writes into an existing export target. A merge bug overwrites or loses previously exported history. Hotspots: utility.py 7 fixes, churn 40. 4 tests in tests/test_incremental_merge.py.
3. CLI orchestration and output writing (sut/chat_exporter/__main__.py). Top hotspot: 7 fixes, churn 71, 67 untested. Line 608 shutil.move moves the user's media folder into the output. That is a destructive move of source data. Line 679 and 792 write the JSON and HTML output.
4. Crypt12/14/15 decryption (sut/chat_exporter/robot_crypt.py). A wrong key or offset blocks the whole export. That fails loud, so it ranks lower, but it gates every encrypted Robot backup. Zero tests seen.
Also: sut/chat_exporter/data_model.py (7 fixes, churn 26) holds the message and chat model that both handlers fill. HandOS path in ios_handler.py and ios_media_handler.py ranks after Robot.
Personal data: phone numbers, contacts (vcards_contacts.py), message text. Output is local HTML and JSON. utility.py line 177 contacts PyPI for a version check, the only network side effect seen.

Happy path for the E2E test [claude]: run chatexporter -a on a small synthetic Robot msgstore.db plus wa.db with one 1:1 chat and one group chat (text, a reply, one media item). Then assert the JSON output holds every message with the right sender, timestamp, reply link and media path, and that an HTML file renders per chat. Frank decides.

Holes:
- Holes: robot_handler.py, tests/test_exporter.py test_robot only runs the command, no fixture db asserts message content.
- Holes: robot_crypt.py, no test file names crypt or decrypt.
- Holes: __main__.py media move (line 608), no test seen.
- Holes: ios_handler.py, test_ios is the same thin smoke shape.
