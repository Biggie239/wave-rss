# Demo-Modus (`WAVE_DEMO_SEED`)

Realistische Beispielinhalte für Design-Audits und Screenshots auf einem eigenen Simulator. Der Leistungs-Befüller, beschrieben in interne Unterlagen (nicht veröffentlicht), erzeugt dagegen gleichförmige Massendaten ohne Bilder; beide sind getrennt und lassen sich unabhängig voneinander nutzen.

## Grenzen der Gültigkeit

- Nur in Entwickler-Builds. Der Code steht vollständig hinter `#if DEBUG` (`Wave/Debug/DemoSeeder.swift`, `Wave/Debug/DemoSeedContent.swift`); Release-Builds und der App Store enthalten ihn nicht.
- Die Fotos und Feed-Symbole liegen in `DemoContent/` im Repository-Wurzelordner, außerhalb des App-Targets. Sie werden nie ins App-Paket kopiert.
- Nur lokal. Ist der iCloud-Abgleich eingeschaltet, verweigert der Befüller den Lauf und schreibt nichts – dieselbe Schutzregel wie beim Leistungs-Befüller, weil Feeds und Ordner sonst im iCloud-Konto landen würden.

## Einschalten

1. Wave im Debug-Build auf einem eigenen Simulator installieren.
2. Mit dem Startargument `WAVE_DEMO_SEED` starten, zum Beispiel über das Schema (Run → Arguments) oder per Startargument im Geräte-Werkzeug.
3. Beim ersten Start einer frischen Installation entweder das Onboarding von Hand durchlaufen (als Gast fortfahren, Name eingeben, „Weiter“, Kategorien überspringen) oder zusätzlich das Startargument `WAVE_DEMO_SKIP_ONBOARDING` setzen: Dann schließt der Befüller das Onboarding selbst ab, und die frische Installation landet direkt auf Start.

`WAVE_DEMO_SKIP_ONBOARDING` wirkt nur zusammen mit `WAVE_DEMO_SEED`, nur in Entwickler-Builds und nur, wenn der Befüller tatsächlich lief (nicht bei eingeschaltetem iCloud-Abgleich). Es legt über den normalen Konto-Weg (`AccountManager`) einen Gast mit dem Namen „Ada“ an und setzt `hasCompletedOnboarding`; Kategorien werden nicht angelegt. Ein bereits abgeschlossenes Konto bleibt unverändert, ein in der App geänderter Name übersteht also weitere Starts.

Die Inhalte entstehen schon beim Start, vor dem Onboarding. Weitere Starts mit dem Argument legen nichts doppelt an: Der Befüller erkennt vorhandene Feeds, Ordner und Artikel an festen Kennungen und ergänzt nur, was fehlt. Was man in der App ändert (gelesen, gemerkt), bleibt erhalten. Die Konsole meldet das Ergebnis als `[DemoSeeder] seeded(insertedFeeds: …, insertedArticles: …)`.

Bilder: Der Befüller findet `DemoContent/` selbst über den Pfad der Quelldatei auf dem Mac, den ein Simulator lesen kann. Liegt der Ordner woanders, gibt man ihn per Umgebungsvariable `WAVE_DEMO_CONTENT_DIR` oder Startargument `-WAVE_DEMO_CONTENT_DIR <Pfad>` an. Jeder Start mit dem Argument richtet die Bildpfade neu aus, ein verschobener Checkout funktioniert also nach einem Neustart wieder. Auf einem echten Gerät gibt es den Mac-Pfad nicht; dort erscheinen die Artikel ohne Bilder.

Zurück zum leeren Zustand geht es nur über Löschen und Neuinstallieren der App.

## Inhalt

- 10 erfundene Publikationen in 4 Ordnern (Nachrichten, Technik, Wissen & Natur, Genuss & Reisen), 6 mit eigenem Symbol, 4 mit dem Buchstaben-Ersatz der App.
- 82 Artikel mit deutschen Überschriften unterschiedlicher Länge (kurz, lang, mit Zahlen, mit Zitat), Autorinnen und Autoren, Daten von vor 30 Minuten bis etwa vier Wochen, gemischt gelesen und ungelesen, 9 Favoriten, 7 „Später lesen“.
- 15 Artikel mit vollständigem, gegliedertem Text: Absätze, Zwischenüberschriften, Liste, Zitat, Link. Die Texte laufen durch den normalen Reader-Weg der App, wie bei einem Volltext-Feed.
- 12 Fotos (CC0, Herkunft in [CREDITS.md](CREDITS.md)), darunter Hochformate zum Prüfen von Bildzuschnitten.
- Ein Artikel mit „Weiterlesen“-Fortschritt (35 %) für die Startseite. Der Reader speichert die Leseposition selbst und stellt sie wieder her; der Zustand ist also ein ganz normaler und im Reader erreichbar.
- Ein heruntergeladener Artikel („Warum die Regionalbahn im Winter pünktlicher sein soll als im Sommer“): Er trägt dieselben Merkmale wie nach einem echten Download (Markierung, Zeitpunkt, gespeicherter Volltext) und erscheint in Gespeichert → Downloads.
- Ein Artikel mit fertiger KI-Zusammenfassung („Hafenfest zieht 40.000 Gäste an“): kurzer deutscher Text und drei Kernpunkte, so abgelegt, wie die App sie nach dem Erzeugen speichert; die Zusammenfassungskarte im Reader zeigt sie sofort.
- Eine feste Reihenfolge der Entdecken-Zeile im Reiter Feeds: Mit `WAVE_DEMO_SEED` entfällt dort das Mischen, es gilt die Katalogreihenfolge (zwei Feeds je Kategorie). Ohne das Argument bleibt es zufällig, im Release-Build sowieso.
- Bewusste Grenzfälle: Artikel ohne Bild (auch mit Volltext), eine sehr lange Überschrift, eine Kurzmeldung mit nur einem Absatz, ein langer Lesetext (etwa 1.100 Wörter), englische Einträge („Open Source Weekly“), ein leerer Ordner („Später sortieren“) und ein Feed ohne Ordner und ohne Artikel („Werkstattnotizen“).

Alle Texte, Namen und Zitate sind erfunden; Links im Text zeigen auf `example.org`. Feed-, Website- und Artikeladressen liegen auf erfundenen Hosts unter der reservierten Endung `.example` (zum Beispiel `fernweh.example`, `rheinblick.example`), die nie auflöst und keine echten Seiten nachahmt; der Reader zeigt diesen Host als Quelle. Hinweis: Eine Installation, die mit einem früheren Stand befüllt wurde (`*.wave-demo.invalid`), bekommt die neuen Feeds zusätzlich; für saubere Screenshots die App löschen und neu installieren.

## Was der Demo-Modus nicht zeigen kann

- Echtes Aktualisieren. Die Feed-Adressen enden auf `.example` und lösen nie auf. „Alle aktualisieren“ meldet diese Feeds deshalb als fehlgeschlagen – erwartet, kein Fehler.
- Volltext nachladen, Bild-Upgrade und „Im Browser öffnen“. Artikel ohne mitgelieferten Text zeigen nur die Vorschau; der Abruf des Originals scheitert.
- Echte Downloads und echte KI-Zusammenfassungen. Beides ist nur als fertiger Zustand je eines Artikels vorhanden; neu erzeugen lässt es sich nicht (die Adressen lösen nicht auf).
- iCloud-Abgleich, Anmeldung mit Apple und Inhalte aus echten Feeds.
- Leistungsmessungen. Dafür bleibt `WAVE_PERF_SEED` zuständig.

## Prüfung

`WaveTests/DemoSeederTests` deckt Mengen, Wiederholungsläufe ohne Dubletten (auch bei Download- und Zusammenfassungszustand), die `.example`-Hosts, das Überspringen des Onboardings, die feste Entdecken-Reihenfolge (`FeedRecommendationEngineTests`), Ergänzung eines unvollständigen Bestands, die Weigerung bei eingeschaltetem iCloud-Abgleich, die Bildpfade und die gegliederte Darstellung jedes Volltexts ab.
