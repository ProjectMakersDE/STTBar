# STTBar 1.9.1 im Mac App Store

App Store Connect hat Version **1.9.1 (26)** für die App-Prüfung angenommen. Version und Einreichung meldeten am 10. Dezember 2026 um 23:13 Uhr MEZ beide `WAITING_FOR_REVIEW`. Die konfigurierte Veröffentlichung erfolgt nach Apples Freigabe. [App Store Connect](https://appstoreconnect.apple.com/apps/6817328154/distribution/macOS/version/9c1febe9-ae8b-4fee-8187-922d0264241a)

| Prüfschritt | Ergebnis |
| --- | --- |
| App Store Build | macOS 1.9.1 (26), `VALID`, Build-ID `0b8fa8ed-c767-405b-b5d1-4ba53ee2804b` |
| Bundle | Deutsch und Englisch deklariert, App und Installer signiert, Quell-Commit `1a5f9980c3dad5d46027cedc71e06fbd3484f722` |
| Paket | SHA-256 `5f771dfeaec72959164f8015962897bee04898cc9a50d8f0bf7a6d1ba05de900` |
| Einreichung | `f9743172-a921-4886-9f0c-fb3dddf84fc3` |
| Lokalisierungen | Name, Untertitel, Beschreibung, Keywords, Werbetext, Versionshinweise und URLs für `de-DE` und `en-US` aus App Store Connect gegengeprüft |
| Screenshots | Sechs verarbeitete Screenshots je Sprache mit neuem Einstiegsbild auf Position eins und fünf übernommenen Bildern in der bisherigen Reihenfolge |
| Angebot | Bisheriger Preisplan und dieselben 174 verfügbaren Länder oder Regionen beim erneuten Abruf bestätigt |

## Diktatbeispiele

Mit zwei synthetischen WAV-Dateien wurde die Transkription über STTBars `NativeBackend` und `RemoteTranscriber` mit einem lokalen Whisper-Dienst ausgeführt. Der Test für beide Sprachen bestand auf macOS. Die Transkripte wurden in jeweils einem temporären TextEdit-Dokument geöffnet und dessen Fenster einzeln aufgenommen. Die App-Store-Bilder kombinieren diese Fensteraufnahmen mit der bestehenden STTBar-Aufnahmeanzeige. OCR und Sichtprüfung bestätigten beide Beispieltexte im finalen Bild.

| Sprache | App-Store-Bild | SHA-256 |
| --- | --- | --- |
| Deutsch | [Diktat am Cursor](../../../AppStore/screenshots/de-DE/00-diktat-am-cursor.png) | `97fd17b4fb0c0f9b2da3ddfe26c8d13944e7d46746a385982d44a6aba2bdbda2` |
| Englisch | [Dictate at the cursor](../../../AppStore/screenshots/en-US/00-dictate-at-the-cursor.png) | `31c25a472d15736c96dc452e4d9a66c1a1ccf11fa8d500b84d573908736caa7e` |
