# STTBar 1.9.0 bei Apple eingereicht

Am 09.12.2026 um 10:22 Uhr (Europe/Berlin) wurde Version **1.9.0 (25)** zur
App-Prüfung eingereicht. Die API meldete danach für die Übermittlung und die
App-Version **Waiting for Review**. Die automatische Veröffentlichung nach
Apples Freigabe bleibt eingestellt.

[Übermittlung in App Store Connect](https://appstoreconnect.apple.com/apps/6817328154/distribution/reviewsubmissions/details/771131a0-8c98-43a3-89ee-fb5ac8abe7fc)

## Paket und Herkunft

- Unveränderter Release-Quellstand `v1.9.0`, Commit `300b08d`, erzeugt von
  semantic-release im [Release-Lauf 48261840435](https://github.com/ProjectMakersDE/STTBar/actions/runs/48261840435) (success).
- App-Store-Variante mit `APPSTORE` und Buildnummer 25 gebaut, Versionsdatei
  im Paket: `commit=300b08d`, ohne `dirty`.
- App mit Apple Distribution, Installer mit „3rd Party Mac Developer
  Installer" signiert. Sandbox, eingebettetes Profil und App-ID geprüft, kein
  Quarantäne-Attribut.
- SHA-256 des Pakets:
  `7a72fbea7a3e3cc7400818a0ea810f630ebf4ede57e06f2d00ffbecced5c1e5d`.
  Das Paket liegt unter `dist-appstore/1.9.0-build25/STTBar.pkg` im Hauptcheckout.
- Upload per `altool` mit API-Schlüssel, Build-ID
  `b021e3c2-962a-4714-b8a4-bdabda89aff2`, nach etwa 2 Minuten `VALID`.
- Version-ID `f8af6f22-72b6-485f-bffa-4beddb00aa21`, Übermittlung
  `771131a0-8c98-43a3-89ee-fb5ac8abe7fc`.

## Store-Eintrag

In Beschreibung (DE/EN) wurden nur zwei Zeilen geändert: das dritte
Tastenkürzel ist der zweite Prompt, und ohne Sprachmodell wird das Transkript
eingefügt. „Neues in dieser Version" und die Prüfhinweise beschreiben 1.9.0.
Alle Texte wurden per API gespeichert und zurückgelesen. Screenshots wurden
übernommen.

174 Länder und Regionen bleiben verfügbar, Festlandchina ist weiterhin
ausgeschlossen. Preise und Verfügbarkeit wurden nicht geändert.

## Nachweise

- [Englische Metadaten](metadata-en.txt), [deutsche Metadaten](metadata-de.txt)
- [Prüfhinweise](review-notes.txt), [Verfügbarkeit](availability.txt)
- [Buildprotokoll](build.log)

Der Build meldete 8 Swift-Warnungen, keine Fehler. Die nativen Tests (245)
liefen vor dem Merge grün.
