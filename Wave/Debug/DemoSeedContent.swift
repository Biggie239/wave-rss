#if DEBUG
import Foundation

/// Invented demo corpus for `DemoSeeder`. Every publication, author,
/// headline, quote and body text here is fictional; links point to the
/// reserved `example.org` domain (article links) and fictional
/// `<slug>.example` hosts (feeds and articles; `.example` never resolves). Image names refer to
/// `DemoContent/Images/*.jpg`, icon names to `DemoContent/Icons/*.png`
/// (sources and licences: `DemoContent/CREDITS.md`).
///
/// Deliberate edge cases for audits: an empty folder, a feed without
/// articles and without folder, feeds without icon (initials fallback),
/// articles without image, a very long headline, a very short body, a
/// long read with reading progress, portrait photos, English entries.
nonisolated enum DemoSeedContent {
    static let emptyFolderNames = ["Später sortieren"]

    static let folderColors: [String: String] = [
        "Nachrichten": "1F4E79",
        "Technik": "5B3E96",
        "Wissen & Natur": "3C7A3A",
        "Genuss & Reisen": "C7652B",
        "Später sortieren": "8E8E93",
    ]

    static let feeds: [DemoFeedSpec] = [
        rheinblick, tagesbogen, schaltkreis, pixelProzess, openSourceWeekly,
        gruenflaeche, sternwarte, fernweh, kuechenzettel, werkstatt,
    ]

    private typealias A = DemoArticleSpec

    // MARK: - Nachrichten

    static let rheinblick = DemoFeedSpec(
        slug: "rheinblick",
        title: "Rheinblick Morgenpost",
        description: "Nachrichten aus der Stadt am Fluss",
        folder: "Nachrichten",
        icon: "rheinblick",
        articles: [
            A(slug: "fahrradstrasse", title: "Nach drei Jahren Planung, zwei Bürgerversammlungen und einem überraschend knappen Ratsbeschluss bekommt die Altstadt ihre durchgehende Fahrradstraße vom Hauptbahnhof bis zum Rheinufer – und die Anwohner sind erstaunlich zufrieden", author: "Jana Wiesmann", hoursAgo: 1.5, summary: "Seit Montag gilt auf 2,4 Kilometern Vorrang für Räder. Die ersten Tage verliefen ruhiger als befürchtet, doch an zwei Kreuzungen wird nachgebessert.", image: "fahrradstrasse", body: DemoBody.fahrradstrasse, isStarred: true),
            A(slug: "hafenfest", title: "Hafenfest zieht 40.000 Gäste an", author: "Tobias Kern", hoursAgo: 5, summary: "Bei bestem Wetter feierte die Stadt das Wochenende am alten Hafenbecken. Die Veranstalter sprechen von einem Rekord.", image: "hafen-boote", body: DemoBody.hafenfest, aiSummary: "Bei bestem Wetter kamen rund 40.000 Gäste zum Hafenfest. So gut besucht war das Fest noch nie. Kritik gab es an zugeparkten Einfahrten und überfüllten Bussen; die Stadt plant einen Pendelbus.", aiTakeaways: ["Rund 40.000 Gäste am Wochenende", "Höhepunkt war die Parade der Traditionsboote", "Für nächstes Jahr ist ein Pendelbus vom Bahnhof geplant"]),
            A(slug: "bruecke", title: "Brücke gesperrt", author: "Redaktion", hoursAgo: 7, summary: "Wegen Prüfarbeiten ist die Nordbrücke bis Freitag nur für Fußgänger frei."),
            A(slug: "haushalt", title: "17,3 Millionen Euro für Schulen: Was im neuen Haushalt steht", author: "Jana Wiesmann", hoursAgo: 20, summary: "Der Rat hat den Doppelhaushalt beschlossen. Die größten Posten gehen an Sanierungen und den Ganztag.", isRead: true),
            A(slug: "stadtbibliothek", title: "„Wir sind kein Bücherlager mehr“: Stadtbibliothek öffnet sonntags", author: "Lea Hoffmann", hoursAgo: 26, summary: "Ab Dezember öffnet die Zentralbibliothek auch am Sonntag. Ehrenamtliche übernehmen einen Teil der Aufsicht.", isReadLater: true),
            A(slug: "wochenmarkt", title: "Wochenmarkt zieht für den Winter in die Markthalle", author: "Tobias Kern", hoursAgo: 30, summary: "Von Dezember bis Februar finden die Stände ihren Platz unter dem Glasdach am Kornplatz.", image: "markt-gemuese", isRead: true),
            A(slug: "laternen", title: "Neue Laternen in 14 Straßen", author: "Redaktion", hoursAgo: 52, summary: "Die Stadtwerke tauschen bis Jahresende rund 600 alte Leuchten gegen sparsame LED-Köpfe.", isRead: true),
            A(slug: "eisbahn", title: "Eisbahn am Rathaus kommt zurück – mit kürzeren Öffnungszeiten", author: "Lea Hoffmann", hoursAgo: 75, summary: "Nach zwei Jahren Pause soll die Eisfläche ab dem ersten Advent wieder stehen.", isRead: true),
            A(slug: "taktverdichtung", title: "Buslinie 7 fährt ab Januar alle zehn Minuten", author: "Tobias Kern", hoursAgo: 120, summary: "Die Verkehrsbetriebe verdichten den Takt auf der meistgenutzten Linie der Stadt.", image: "bahnsteig", isRead: true),
            A(slug: "ehrenamt", title: "Preis für Ehrenamt geht an Tafel-Team aus dem Nordviertel", author: "Lea Hoffmann", hoursAgo: 200, summary: "Seit zwölf Jahren verteilt die Initiative Lebensmittel an Bedürftige. Jetzt wurde sie ausgezeichnet.", isRead: true),
            A(slug: "uferweg", title: "Uferweg wird breiter", author: "Redaktion", hoursAgo: 340, summary: "Der Ausbau zwischen Altem Zoll und Yachthafen soll im Frühjahr beginnen.", isRead: true),
            A(slug: "stadtarchiv", title: "Stadtarchiv digitalisiert 120 Jahre Ratsprotokolle", author: "Jana Wiesmann", hoursAgo: 520, summary: "Ein Forschungsprojekt macht die handschriftlichen Bände bis 2028 online durchsuchbar.", isRead: true, isStarred: true),
        ]
    )

    static let tagesbogen = DemoFeedSpec(
        slug: "tagesbogen",
        title: "Der Tagesbogen",
        description: "Hintergründe zum Tag",
        folder: "Nachrichten",
        icon: nil,
        articles: [
            A(slug: "regionalbahn", title: "Warum die Regionalbahn im Winter pünktlicher sein soll als im Sommer", author: "Malte Brenner", hoursAgo: 3, summary: "Ein neuer Fahrplan setzt auf Puffer statt auf Tempo. Pendler müssen sich auf längere Fahrzeiten einstellen – und auf weniger Ausfälle hoffen.", image: "bahnsteig", body: DemoBody.regionalbahn, isDownloaded: true),
            A(slug: "pflege", title: "Pflegeberufe: Ausbildungszahlen steigen das dritte Jahr in Folge", author: "Sabine Ortlieb", hoursAgo: 9, summary: "Mehr junge Menschen entscheiden sich für die Pflege. Doch die Abbruchquote bleibt hoch."),
            A(slug: "wohnen", title: "Wohnen auf dem Supermarkt: Ein Modell macht Schule", author: "Malte Brenner", hoursAgo: 14, summary: "Flachdächer von Discountern werden aufgestockt. Was das für Mieten und Stadtbild bedeutet.", image: "altstadt-abend"),
            A(slug: "wahlbeteiligung", title: "Wahlbeteiligung bei Jugendlichen: 3 Thesen, 1 Überraschung", author: "Sabine Ortlieb", hoursAgo: 28, summary: "Eine neue Auswertung zeigt, dass Erstwählende häufiger abstimmen als ihr Ruf.", isRead: true),
            A(slug: "kommentar-tempo", title: "Kommentar: Mehr Gelassenheit beim Tempo", author: "Henrik Saal", hoursAgo: 33, summary: "Die Debatte um Tempolimits wird lauter, die Argumente werden nicht besser. Ein Plädoyer für weniger Aufregung."),
            A(slug: "ehrenamt-feuerwehr", title: "Freiwillige Feuerwehren suchen Nachwuchs – und finden ihn im Netz", author: "Malte Brenner", hoursAgo: 60, summary: "Kurze Videos aus dem Alltag der Wehren bringen mehr Bewerbungen als jede Plakatkampagne.", isRead: true, isReadLater: true),
            A(slug: "grundsteuer", title: "Grundsteuer: Was sich 2027 für Eigentümer ändert", author: "Sabine Ortlieb", hoursAgo: 98, summary: "Die Hebesätze vieler Gemeinden stehen fest. Ein Überblick über die wichtigsten Fragen.", isRead: true),
            A(slug: "interview-landarzt", title: "„Ich mache Hausbesuche mit dem E-Bike“", author: "Henrik Saal", hoursAgo: 150, summary: "Eine Landärztin über volle Wartezimmer, lange Wege und warum sie trotzdem bleibt.", image: "alpenwiese", isRead: true),
            A(slug: "statistik-pendeln", title: "Im Schnitt 17 Kilometer: So weit pendeln die Deutschen", author: "Malte Brenner", hoursAgo: 260, summary: "Neue Zahlen zeigen, dass der Arbeitsweg wieder länger wird – trotz Homeoffice.", isRead: true),
            A(slug: "jahresrueckblick", title: "Was von diesem Herbst bleibt", author: "Henrik Saal", hoursAgo: 600, summary: "Eine persönliche Bilanz der Nachrichtenwochen zwischen Erntedank und erstem Frost.", isRead: true),
        ]
    )

    // MARK: - Technik

    static let schaltkreis = DemoFeedSpec(
        slug: "schaltkreis",
        title: "Schaltkreis",
        description: "Technik, die den Alltag verändert",
        folder: "Technik",
        icon: "schaltkreis",
        articles: [
            A(slug: "heimspeicher", title: "Heimspeicher im Test: Wann sich ein Akku für die Solaranlage wirklich lohnt", author: "Nils Hartwig", hoursAgo: 2, summary: "Wir haben drei Speichergrößen ein Jahr lang an einem Einfamilienhaus gemessen. Das Ergebnis fällt differenzierter aus als die Werbung.", image: "solardach", body: DemoBody.heimspeicher, isReadLater: true),
            A(slug: "kurzmeldung-update", title: "Kurz notiert: Router-Update schließt Lücke", author: "Redaktion", hoursAgo: 4, summary: "Ein Sicherheitsupdate für verbreitete Heimrouter steht bereit.", body: DemoBody.kurzmeldung),
            A(slug: "e-reader", title: "E-Reader mit Farbdisplay: Fünf Geräte im Vergleich", author: "Carla Witt", hoursAgo: 11, summary: "Farbige E-Ink-Displays sind erwachsen geworden. Für Comics reicht es, für Fotos noch nicht.", isRead: true),
            A(slug: "passkeys", title: "Passkeys erklärt: Warum das Passwort langsam verschwindet", author: "Nils Hartwig", hoursAgo: 22, summary: "Immer mehr Dienste bieten die Anmeldung ohne Passwort an. Was dahintersteckt und worauf man achten sollte.", isStarred: true),
            A(slug: "kabelsalat", title: "Kabelsalat adé? USB-C im ganzen Haushalt", author: "Carla Witt", hoursAgo: 36, summary: "Vom Rasierer bis zur Taschenlampe: Ein Selbstversuch mit nur noch einem Ladekabel.", image: "fahrradstrasse", isRead: true),
            A(slug: "smart-home-strom", title: "Wie viel Strom verbraucht ein Smart Home im Standby?", author: "Nils Hartwig", hoursAgo: 72, summary: "Zwölf Geräte, ein Messgerät, vier Wochen: Die Summe der kleinen Verbraucher überrascht.", isRead: true),
            A(slug: "reparatur", title: "Recht auf Reparatur: Was Händler ab 2027 leisten müssen", author: "Carla Witt", hoursAgo: 110, summary: "Ersatzteile, Anleitungen, Fristen – die neuen Pflichten im Überblick.", isRead: true),
            A(slug: "satelliten-internet", title: "Internet per Satellit auf der Alm: Ein Erfahrungsbericht", author: "Nils Hartwig", hoursAgo: 170, summary: "Zwei Wochen Arbeiten auf 1.600 Metern Höhe. Was funktioniert hat und was nicht.", image: "alpenwiese", isRead: true),
            A(slug: "tastaturen", title: "Mechanische Tastaturen: Hobby oder Hilfe für den Rücken?", author: "Carla Witt", hoursAgo: 230, summary: "Ergonomen und Enthusiasten sind sich überraschend einig – zumindest in einem Punkt.", isRead: true),
            A(slug: "backup-321", title: "Die 3-2-1-Regel: Backups, die wirklich helfen", author: "Nils Hartwig", hoursAgo: 410, summary: "Drei Kopien, zwei Medien, ein Ort außer Haus. So setzt man die Faustregel ohne Aufwand um.", isRead: true, isStarred: true),
            A(slug: "kopfhoerer", title: "Offene Kopfhörer beim Sport: Sicherer, aber auch besser?", author: "Carla Witt", hoursAgo: 640, summary: "Knochenschall und offene Bauformen im Lauftest.", isRead: true),
        ]
    )

    static let pixelProzess = DemoFeedSpec(
        slug: "pixel-prozess",
        title: "Pixel & Prozess",
        description: "Über Gestaltung, Werkzeuge und gute Software",
        folder: "Technik",
        icon: "pixel-prozess",
        articles: [
            A(slug: "lesetypografie", title: "Warum gute Lesetypografie auf dem Telefon mit dem Zeilenabstand beginnt", author: "Ida Lorenz", hoursAgo: 6, summary: "Schriftgröße bekommt die meiste Aufmerksamkeit. Dabei entscheiden Zeilenlänge und Abstand oft mehr über die Lesbarkeit.", body: DemoBody.lesetypografie, isStarred: true),
            A(slug: "dunkelmodus", title: "Dunkelmodus ist kein invertierter Hellmodus", author: "Ida Lorenz", hoursAgo: 19, summary: "Fünf Fehler, die beim Gestalten für dunkle Oberflächen immer wieder passieren.", isRead: true),
            A(slug: "leere-zustaende", title: "Leere Zustände: Die unterschätzten Bildschirme einer App", author: "Paul Achterberg", hoursAgo: 45, summary: "Was eine App zeigt, wenn noch nichts da ist, entscheidet oft über den ersten Eindruck.", isReadLater: true),
            A(slug: "icons", title: "Zwölf Pixel, ein Gedanke: Über das Zeichnen kleiner Symbole", author: "Paul Achterberg", hoursAgo: 80, summary: "Warum Symbole in Listen anders funktionieren müssen als auf Werbeflächen.", isRead: true),
            A(slug: "barrierefreiheit-checkliste", title: "Barrierefreiheit: Eine Checkliste für die letzte Woche vor dem Release", author: "Ida Lorenz", hoursAgo: 130, summary: "Kontraste, Beschriftungen, Schriftgrößen – was man in fünf Tagen noch prüfen kann.", isRead: true),
            A(slug: "animation", title: "Bewegung mit Absicht", author: "Paul Achterberg", hoursAgo: 190, summary: "Animationen sollen erklären, nicht unterhalten. Drei Beispiele aus dem Alltag.", isRead: true),
            A(slug: "farben", title: "Akzentfarben: Weniger ist meistens mehr", author: "Ida Lorenz", hoursAgo: 300, summary: "Eine Farbe für Handlungen, eine für Zustände – und warum es dabei bleiben sollte.", isRead: true),
            A(slug: "werkzeugwechsel", title: "Wir haben unser Design-Werkzeug gewechselt. Ein Jahr danach.", author: "Paul Achterberg", hoursAgo: 470, summary: "Was besser wurde, was schlechter, und was wir heute anders machen würden.", isRead: true),
            A(slug: "schriftwahl", title: "Serife oder nicht? Eine kleine Entscheidungshilfe für Lese-Apps", author: "Ida Lorenz", hoursAgo: 700, summary: "Die Frage ist älter als jeder Bildschirm. Die Antwort hängt vom Text ab.", isRead: true),
        ]
    )

    static let openSourceWeekly = DemoFeedSpec(
        slug: "open-source-weekly",
        title: "Open Source Weekly",
        description: "Notes from the world of open software",
        folder: "Technik",
        icon: nil,
        articles: [
            A(slug: "maintainer-burnout", title: "What We Learned From Asking 300 Maintainers About Their Weekends", author: "Robin Ashford", hoursAgo: 8, summary: "A small survey with a clear message: most projects run on evenings, goodwill and very little sleep.", body: DemoBody.maintainers),
            A(slug: "release-notes", title: "Writing Release Notes People Actually Read", author: "Dana Okafor", hoursAgo: 40, summary: "Short sentences, real examples, and one rule we never break.", isRead: true),
            A(slug: "funding", title: "Five Ways Small Projects Get Funded in 2026", author: "Robin Ashford", hoursAgo: 96, summary: "From sponsorship platforms to public grants: an overview with honest numbers.", isRead: true, isStarred: true),
            A(slug: "docs-first", title: "Docs First, Code Second", author: "Dana Okafor", hoursAgo: 180, summary: "Why one team now writes the README before the first line of code.", isRead: true),
            A(slug: "good-first-issues", title: "“Good First Issue” Is Not Enough", author: "Robin Ashford", hoursAgo: 330, summary: "New contributors need context, not just a label.", isRead: true),
            A(slug: "licenses", title: "A Plain-Language Guide to Software Licences", author: "Dana Okafor", hoursAgo: 560, summary: "Permissive, copyleft, public domain – what each one means for the people using your code.", isRead: true),
        ]
    )

    // MARK: - Wissen & Natur

    static let gruenflaeche = DemoFeedSpec(
        slug: "gruenflaeche",
        title: "Grünfläche",
        description: "Natur, Klima und Umwelt vor der Haustür",
        folder: "Wissen & Natur",
        icon: "gruenflaeche",
        articles: [
            A(slug: "waldumbau", title: "Vom Fichtenforst zum Mischwald: Ein Revier in der Umstellung", author: "Theresa Brandl", hoursAgo: 4, summary: "Trockenheit und Borkenkäfer haben ganze Hänge kahl gemacht. Eine Försterin zeigt, wie der Wald von morgen wachsen soll.", image: "fichtenwald", body: DemoBody.waldumbau),
            A(slug: "windpark", title: "12 Windräder, 3 Dörfer, 1 Genossenschaft", author: "Jonas Peek", hoursAgo: 12, summary: "Wie eine Bürgerenergie-Gesellschaft ihren Windpark plante – und warum der Widerstand kleiner war als erwartet.", image: "windpark", body: DemoBody.windpark, isStarred: true),
            A(slug: "buchenwald", title: "Was Farne über den Zustand eines Waldes verraten", author: "Theresa Brandl", hoursAgo: 25, summary: "Zeigerpflanzen sind ein unterschätztes Werkzeug. Ein Spaziergang mit einer Botanikerin.", image: "buchenwald-farne", body: DemoBody.farne),
            A(slug: "igel", title: "Igel im Garten: Laub liegen lassen", author: "Jonas Peek", hoursAgo: 48, summary: "Warum der aufgeräumte Garten im Herbst für viele Tiere ein Problem ist.", isRead: true),
            A(slug: "regenwasser", title: "Regenwasser sammeln: Lohnt sich die Zisterne?", author: "Theresa Brandl", hoursAgo: 90, summary: "Eine Beispielrechnung für ein Reihenhaus mit kleinem Garten.", image: "solardach", isRead: true),
            A(slug: "stadtbaeume", title: "Welche Stadtbäume den Klimawandel überstehen", author: "Jonas Peek", hoursAgo: 140, summary: "Kommunen testen neue Arten an Straßen und Plätzen. Erste Ergebnisse liegen vor.", isRead: true),
            A(slug: "insektensommer", title: "Insektenzählung: 4.812 Beobachtungen in sechs Wochen", author: "Theresa Brandl", hoursAgo: 210, summary: "Freiwillige haben im Sommer Insekten gezählt. Die Auswertung macht Hoffnung – mit Einschränkungen.", isRead: true),
            A(slug: "moor", title: "Moore speichern mehr Kohlenstoff als gedacht", author: "Jonas Peek", hoursAgo: 380, summary: "Eine Langzeitstudie liefert neue Zahlen – und eine Warnung.", image: "alpenwiese", isRead: true),
            A(slug: "kompost", title: "Kompost für Anfänger", author: "Theresa Brandl", hoursAgo: 500, summary: "Grün, braun, feucht, luftig: Mehr muss man fürs Erste nicht wissen.", isRead: true),
            A(slug: "laerm", title: "Leise Straßen: Was Flüsterasphalt wirklich bringt", author: "Jonas Peek", hoursAgo: 690, summary: "Messungen an drei Teststrecken zeigen, wie lange der Effekt anhält.", isRead: true),
        ]
    )

    static let sternwarte = DemoFeedSpec(
        slug: "sternwarte-nord",
        title: "Sternwarte Nord",
        description: "Der Himmel über uns, verständlich erklärt",
        folder: "Wissen & Natur",
        icon: nil,
        articles: [
            A(slug: "mond-beobachten", title: "Den Mond beobachten: Warum Halbmond schöner ist als Vollmond", author: "Dr. Elena Voss", hoursAgo: 10, summary: "Wer Krater sehen will, sollte nicht auf den Vollmond warten. Eine Anleitung für den ersten Abend am Fernrohr.", image: "mond", body: DemoBody.mond, isReadLater: true),
            A(slug: "sternschnuppen", title: "Sternschnuppen im Dezember: Die besten Nächte", author: "Dr. Elena Voss", hoursAgo: 34, summary: "Der Meteorstrom erreicht Mitte des Monats sein Maximum. Mit etwas Glück sind bis zu 100 Meteore pro Stunde zu sehen.", image: "mond"),
            A(slug: "lichtverschmutzung", title: "Lichtverschmutzung: Wie dunkel ist es noch bei uns?", author: "Kai Rensing", hoursAgo: 70, summary: "Eine Messkampagne mit Freiwilligen zeigt, wo man noch die Milchstraße sehen kann.", isRead: true),
            A(slug: "fernglas", title: "Mit dem Fernglas zu den Jupitermonden", author: "Kai Rensing", hoursAgo: 160, summary: "Man braucht kein Teleskop, um die vier großen Monde zu sehen. Nur eine ruhige Hand.", isRead: true),
            A(slug: "winterhimmel", title: "Der Winterhimmel in 5 Sternbildern", author: "Dr. Elena Voss", hoursAgo: 280, summary: "Orion, Stier, Zwillinge, Fuhrmann und Großer Hund – so findet man sie.", isRead: true),
            A(slug: "planetarium", title: "Das Planetarium wird 50", author: "Kai Rensing", hoursAgo: 450, summary: "Ein Rückblick auf fünf Jahrzehnte Sternenshows unter der Kuppel.", isRead: true),
            A(slug: "ufo", title: "Nein, das war kein Ufo", author: "Kai Rensing", hoursAgo: 620, summary: "Die meisten Meldungen über seltsame Lichter haben eine einfache Erklärung.", isRead: true),
        ]
    )

    // MARK: - Genuss & Reisen

    static let fernweh = DemoFeedSpec(
        slug: "fernweh",
        title: "Fernweh Journal",
        description: "Reisen, langsam erzählt",
        folder: "Genuss & Reisen",
        icon: "fernweh",
        articles: [
            A(slug: "alpenwiese-longread", title: "Sieben Tage zu Fuß von Hütte zu Hütte: Eine Wanderung durch das Werdenfelser Land", author: "Marlene Asch", hoursAgo: 16, summary: "Keine Gipfelrekorde, kein Zeitplan: Eine Woche zu Fuß durch Wiesen, Wälder und über Pässe – und was man dabei über das Gehen lernt.", image: "alpenwiese", body: DemoBody.longread, readingProgress: 0.35),
            A(slug: "nikosia", title: "Nikosia im Schatten: Ein Spaziergang durch die Gassen der Altstadt", author: "Felix Raab", hoursAgo: 44, summary: "Mittags ist es heiß, abends voll. Wer die Stadt verstehen will, geht morgens los.", image: "gasse-nikosia", body: DemoBody.nikosia),
            A(slug: "innsbruck", title: "Blaue Stunde in der Altstadt", author: "Marlene Asch", hoursAgo: 66, summary: "Wenn die Läden schließen und die Laternen angehen, gehört die Altstadt für eine Stunde den Spaziergängern.", image: "altstadt-abend", body: DemoBody.blaueStunde, isRead: true, isStarred: true),
            A(slug: "nachtzug", title: "Mit dem Nachtzug ans Meer: 11 Stunden, 1 Abteil, 0 Reue", author: "Felix Raab", hoursAgo: 100, summary: "Ein Selbstversuch mit Liegewagen, Frühstücksbeutel und Sonnenaufgang über der Küste.", image: "bahnsteig", isRead: true),
            A(slug: "hafenstadt", title: "Bunte Boote, stille Kanäle", author: "Marlene Asch", hoursAgo: 145, summary: "Eine Bootsfahrt durch ein Netz aus Wasserwegen, in dem die Zeit langsamer zu laufen scheint.", image: "hafen-boote", isRead: true),
            A(slug: "packliste", title: "Die Packliste, die wir wirklich benutzen", author: "Felix Raab", hoursAgo: 250, summary: "Nach zwanzig Reisen ist sie kürzer geworden. Hier ist sie.", isRead: true, isReadLater: true),
            A(slug: "regenreise", title: "Plädoyer für den Urlaub im Regen", author: "Marlene Asch", hoursAgo: 360, summary: "Leere Museen, volle Cafés und Wanderwege für sich allein.", isRead: true),
            A(slug: "fahrradurlaub", title: "Radreise ohne Gepäck: Wie der Koffer von Hotel zu Hotel kommt", author: "Felix Raab", hoursAgo: 480, summary: "Gepäcktransport ist kein Luxus mehr. Ein Überblick über Anbieter und Preise.", image: "fahrradstrasse", isRead: true),
            A(slug: "zuhause", title: "Zuhause ist auch ein Reiseziel", author: "Marlene Asch", hoursAgo: 720, summary: "Ein Wochenende als Tourist in der eigenen Stadt.", isRead: true),
        ]
    )

    static let kuechenzettel = DemoFeedSpec(
        slug: "kuechenzettel",
        title: "Küchenzettel",
        description: "Saisonal kochen ohne Umwege",
        folder: "Genuss & Reisen",
        icon: "kuechenzettel",
        articles: [
            A(slug: "markt-zucchini", title: "Was der Markt im Spätsommer hergibt – und drei Rezepte dafür", author: "Ben Okonkwo", hoursAgo: 0.5, summary: "Zucchini, Paprika, Frühlingszwiebeln: Drei schnelle Gerichte aus einem Einkauf.", image: "markt-gemuese", body: DemoBody.markt),
            A(slug: "kuerbis", title: "Kürbissuppe, aber anders", author: "Ben Okonkwo", hoursAgo: 23, summary: "Mit gerösteten Kernen, Apfel und einer Prise Chili wird der Klassiker frisch.", isStarred: true),
            A(slug: "brot", title: "Brot backen ohne Kneten: Das 5-Minuten-Grundrezept", author: "Merve Yıldız", hoursAgo: 47, summary: "Mehl, Wasser, Salz, Hefe und viel Zeit. Mehr braucht ein guter Laib nicht.", isRead: true),
            A(slug: "reste", title: "Resteküche: 7 Ideen für übrig gebliebenen Reis", author: "Ben Okonkwo", hoursAgo: 85, summary: "Von gebratenem Reis bis Reisbällchen – nichts muss in den Müll.", isRead: true),
            A(slug: "gewuerze", title: "„Salz ist das wichtigste Gewürz“: Eine Köchin über Grundlagen", author: "Merve Yıldız", hoursAgo: 125, summary: "Wer gut würzen kann, braucht weniger Rezepte. Eine Lektion in fünf Schritten.", isRead: true, isReadLater: true),
            A(slug: "einkochen", title: "Einkochen wie früher, nur sicherer", author: "Ben Okonkwo", hoursAgo: 240, summary: "Gläser, Temperaturen, Haltbarkeit: Was man beim Einmachen beachten sollte.", isRead: true),
            A(slug: "kaffee", title: "Filterkaffee ist zurück", author: "Merve Yıldız", hoursAgo: 390, summary: "Warum die einfachste Zubereitung wieder in Mode ist.", isRead: true),
            A(slug: "wintergemuese", title: "Wintergemüse, das Spaß macht", author: "Ben Okonkwo", hoursAgo: 580, summary: "Pastinake, Schwarzwurzel, Topinambur: drei Knollen, drei Ideen.", isRead: true),
        ]
    )

    /// No folder, no icon, no articles: covers the unsorted section and
    /// the empty article list of a feed.
    static let werkstatt = DemoFeedSpec(
        slug: "werkstattnotizen",
        title: "Werkstattnotizen",
        description: "Ein Blog, der lange nichts veröffentlicht hat",
        folder: nil,
        icon: nil,
        articles: []
    )
}

// MARK: - Article bodies

/// Structured HTML bodies. They go through the app's normal
/// `ArticleExtractor` path in the Reader, exactly like a full-text feed.
nonisolated enum DemoBody {
    static let fahrradstrasse = """
    <article>
    <p>Wer am Montagmorgen mit dem Rad vom Hauptbahnhof Richtung Rheinufer fuhr, merkte zuerst: nichts Besonderes. Und genau das war das Ziel. Seit Wochenbeginn ist die Achse durch die Altstadt auf 2,4 Kilometern als Fahrradstraße ausgewiesen. Autos dürfen weiter hinein, aber nur noch als Gäste.</p>
    <p>Die Stadtverwaltung hatte sich auf Beschwerden eingestellt. Eingegangen sind bis Mittwoch genau elf, davon vier zur Beschilderung und drei zu den neuen Parkbuchten für Lieferdienste.</p>
    <h2>Was sich konkret geändert hat</h2>
    <p>Die meisten Änderungen sind klein, zusammen aber deutlich spürbar:</p>
    <ul>
    <li>Radfahrende dürfen nebeneinander fahren, Tempo 30 gilt für alle.</li>
    <li>An sechs Kreuzungen hat die Fahrradstraße Vorfahrt.</li>
    <li>Zwölf Parkplätze sind zu Ladezonen und Radbügeln geworden.</li>
    <li>Durchgangsverkehr wird an zwei Stellen mit Pollern umgeleitet.</li>
    </ul>
    <h2>Zwei Kreuzungen machen Sorgen</h2>
    <p>Nicht überall läuft es rund. An der Einmündung zur Gerberstraße und am Alten Zoll stauen sich morgens Autos, die früher geradeaus fuhren und jetzt abbiegen müssen. Die Verwaltung will dort die Ampelphasen anpassen und die Markierung deutlicher machen.</p>
    <blockquote>„Wir haben nie behauptet, dass am ersten Tag alles perfekt ist. Wir schauen jetzt sechs Wochen genau hin und bessern nach, wo es hakt“, sagt Verkehrsplanerin Miriam Albers.</blockquote>
    <p>Anwohnerin Ruth Kessler, die seit dreißig Jahren in der Gerberstraße wohnt, ist trotzdem zufrieden: Es sei leiser geworden, und ihre Enkel dürften jetzt allein zur Schule fahren.</p>
    <h2>Wie es weitergeht</h2>
    <p>Bis Ende Januar sollen Zählstellen erfassen, wie viele Räder und Autos die Strecke nutzen. Die Ergebnisse will die Stadt im Frühjahr veröffentlichen. Wer Hinweise hat, kann sie über das <a href="https://example.org/stadt/fahrradstrasse">Beteiligungsportal der Stadt</a> melden.</p>
    </article>
    """

    static let hafenfest = """
    <article>
    <p>Drei Tage, vierzig Stände, zwei Bühnen und ein Wetter, das sich die Veranstalter nicht besser hätten wünschen können: Das Hafenfest am alten Becken war in diesem Jahr so gut besucht wie nie. Rund 40.000 Gäste zählte die Festleitung bis Sonntagabend.</p>
    <h2>Von der Bootsparade bis zum Kinderhafen</h2>
    <p>Höhepunkt war am Samstag die Parade der Traditionsboote. Mehr als zwanzig Schiffe fuhren in einer langen Reihe an der Kaimauer vorbei, manche über hundert Jahre alt. Am Kinderhafen konnten die Jüngsten eigene Holzboote bauen und im Wasserbecken testen.</p>
    <ul>
    <li>Samstag: Bootsparade und Live-Musik bis Mitternacht</li>
    <li>Sonntag: Familienprogramm und Flohmarkt auf der Mole</li>
    <li>Ganztägig: Rundfahrten mit dem Barkassenverein</li>
    </ul>
    <blockquote>„Man merkt, dass die Leute wieder Lust haben, zusammen draußen zu sein. Am Samstagabend war die Mole voll bis zur letzten Bank“, sagt Festleiter Jonas Gerdes.</blockquote>
    <h2>Kritik an den Wegen</h2>
    <p>Nicht alle waren glücklich. Anwohnerinnen klagten über zugeparkte Einfahrten, und die Busse ins Hafenviertel waren am Abend überfüllt. Für das nächste Jahr will die Stadt einen Pendelbus vom Bahnhof einrichten.</p>
    <p>Fotos und das Programm des nächsten Jahres stehen auf der <a href="https://example.org/hafenfest">Seite des Festvereins</a>.</p>
    </article>
    """

    static let regionalbahn = """
    <article>
    <p>Es klingt wie ein Widerspruch: Die Regionalbahn wird langsamer, damit sie schneller ankommt. Mit dem Fahrplanwechsel im Dezember verlängern sich auf drei Linien die Fahrzeiten um zwei bis vier Minuten. Im Gegenzug sollen Anschlüsse in den Knotenbahnhöfen deutlich zuverlässiger klappen.</p>
    <h2>Puffer statt Bestzeit</h2>
    <p>Bisher waren die Fahrpläne auf Kante genäht. Schon eine Minute Verspätung an einem eingleisigen Abschnitt reichte, um den Gegenzug aufzuhalten – und mit ihm alle Anschlüsse. Die neuen Puffer sollen diese Kettenreaktion bremsen.</p>
    <blockquote>„Ein Zug, der planmäßig zwei Minuten länger braucht und dafür ankommt, ist für Pendler mehr wert als einer, der auf dem Papier schnell ist“, sagt Betriebsleiter Stefan Morgenroth.</blockquote>
    <h2>Was Fahrgäste wissen sollten</h2>
    <ul>
    <li>Die meisten Abfahrtszeiten verschieben sich um höchstens fünf Minuten.</li>
    <li>Am Knoten Mittelstadt warten Anschlusszüge künftig bis zu vier Minuten.</li>
    <li>Die Abendverbindung nach 22 Uhr entfällt auf einer Linie, eine neue kommt um 23:10 Uhr hinzu.</li>
    </ul>
    <p>Ob die Rechnung aufgeht, wird sich erst im Winter zeigen, wenn Laub, Frost und Krankheitsausfälle den Betrieb ohnehin belasten. Der Fahrgastverband will die Pünktlichkeit monatlich auswerten. Den vollständigen Fahrplan gibt es als <a href="https://example.org/fahrplan-2027">PDF beim Verkehrsverbund</a>.</p>
    </article>
    """

    static let heimspeicher = """
    <article>
    <p>Eine Solaranlage auf dem Dach ist heute fast Standard. Die Frage, die danach kommt, lautet fast immer: Brauche ich auch einen Speicher? Wir haben drei Speichergrößen ein Jahr lang an einem Einfamilienhaus mit 9,8 Kilowatt Peak gemessen.</p>
    <h2>Der Aufbau</h2>
    <p>Das Testhaus liegt in Süddeutschland, vier Personen, Wärmepumpe, kein Elektroauto. Wir haben den Speicher alle vier Monate getauscht und die Daten mit dem Wetter abgeglichen.</p>
    <ul>
    <li>Kleiner Speicher: 5 Kilowattstunden</li>
    <li>Mittlerer Speicher: 10 Kilowattstunden</li>
    <li>Großer Speicher: 15 Kilowattstunden</li>
    </ul>
    <h2>Das Ergebnis</h2>
    <p>Der Eigenverbrauch stieg mit dem kleinen Speicher von 31 auf 52 Prozent. Der mittlere schaffte 61 Prozent, der große nur noch 64. Ab einer gewissen Größe steht der Akku also vor allem im Winter halb leer herum.</p>
    <blockquote>„Die beste Speichergröße ist fast immer kleiner, als man denkt. Entscheidend ist der Verbrauch am Abend, nicht die Größe der Anlage“, sagt Energieberaterin Katrin Vollmer.</blockquote>
    <h2>Rechnet sich das?</h2>
    <p>Bei heutigen Preisen amortisiert sich der kleine Speicher nach etwa elf Jahren, der große erst nach über sechzehn. Wer ein Elektroauto plant, sollte anders rechnen. Unsere Messdaten haben wir als <a href="https://example.org/schaltkreis/speichertest-daten">Tabelle zum Download</a> bereitgestellt.</p>
    </article>
    """

    /// Deliberately tiny full text: the very-short-body edge case.
    static let kurzmeldung = """
    <article>
    <p>Für mehrere verbreitete Heimrouter steht ein Sicherheitsupdate bereit. Es wird automatisch verteilt; wer die Automatik abgeschaltet hat, sollte es heute von Hand einspielen.</p>
    </article>
    """

    static let lesetypografie = """
    <article>
    <p>Fragt man, was einen Text auf dem Telefon gut lesbar macht, lautet die erste Antwort fast immer: eine größere Schrift. Das stimmt, aber es ist nur die halbe Wahrheit. Mindestens so wichtig sind Zeilenlänge, Zeilenabstand und der Raum zwischen den Absätzen.</p>
    <h2>Zeilenlänge: das unsichtbare Maß</h2>
    <p>Auf einem Telefon im Hochformat ist die Zeile von selbst kurz. Das Problem entsteht im Querformat und auf Tablets, wo Texte schnell über hundert Zeichen breit werden. Das Auge verliert am Zeilenende den Anschluss.</p>
    <ul>
    <li>Gut lesbar sind etwa 45 bis 75 Zeichen pro Zeile.</li>
    <li>Der Zeilenabstand sollte mit der Zeilenlänge wachsen.</li>
    <li>Absätze brauchen Luft, aber keine Leerzeile wie im Brief.</li>
    </ul>
    <h2>Abstand ist kein Selbstzweck</h2>
    <p>Zu viel Zeilenabstand zerreißt einen Text genauso wie zu wenig. Die Zeilen wirken dann wie einzelne Sätze statt wie ein zusammenhängender Gedanke.</p>
    <blockquote>„Typografie ist gut, wenn man sie nicht bemerkt. Wenn jemand sagt, ein Text lese sich angenehm, haben wir alles richtig gemacht“, sagt die Schriftgestalterin Hanna Seidl.</blockquote>
    <h2>Und die Schriftgröße?</h2>
    <p>Sie bleibt wichtig – vor allem, weil viele Menschen sie in den Systemeinstellungen ändern. Eine Lese-App sollte diese Wahl respektieren und das Layout mitwachsen lassen. Wer tiefer einsteigen will, findet eine gute Einführung im <a href="https://example.org/typografie/grundlagen">Typografie-Glossar</a>.</p>
    </article>
    """

    static let maintainers = """
    <article>
    <p>We asked 300 open-source maintainers a simple question: when do you actually work on your project? The answers were less surprising than they were sobering. Two thirds said evenings and weekends; only one in ten is paid for any of it.</p>
    <h2>The numbers</h2>
    <ul>
    <li>68% work on their project mainly in their free time.</li>
    <li>41% have thought about stepping back in the last year.</li>
    <li>Only 12% receive regular funding of any kind.</li>
    </ul>
    <h2>What helps</h2>
    <p>The most common wish was not money, but help with the boring parts: triaging issues, reviewing small pull requests, keeping documentation current.</p>
    <blockquote>“A kind, well-written bug report makes my week. A rude one can ruin it,” one maintainer of a mid-sized library wrote.</blockquote>
    <p>The full survey and our method are available on <a href="https://example.org/oss-weekly/survey-2026">our survey page</a>.</p>
    </article>
    """

    static let waldumbau = """
    <article>
    <p>Wo vor fünf Jahren noch dichte Fichten standen, wachsen heute junge Buchen, Eichen und Weißtannen zwischen Brombeeren und Totholz. Revierförsterin Sophie Kranz geht langsam den Hang hinauf und zeigt auf kniehohe Bäumchen, die mit Holzpfählen markiert sind.</p>
    <h2>Warum die Fichte geht</h2>
    <p>Die Fichte war jahrzehntelang der Brotbaum der Forstwirtschaft: schnell gewachsen, gerade, gut zu verkaufen. Doch sie liebt es kühl und feucht. Nach mehreren trockenen Sommern hatte der Borkenkäfer leichtes Spiel.</p>
    <h2>Der Plan für die nächsten 50 Jahre</h2>
    <ul>
    <li>Mindestens vier Baumarten pro Fläche, damit ein Schädling nicht alles trifft.</li>
    <li>Natürliche Verjüngung dort, wo alte Mutterbäume stehen.</li>
    <li>Pflanzungen nur, wo der Boden es zulässt.</li>
    <li>Totholz bleibt liegen, als Lebensraum und Wasserspeicher.</li>
    </ul>
    <blockquote>„Ich werde den Wald, den wir heute pflanzen, nicht mehr erwachsen sehen. Das ist in Ordnung. Wir arbeiten für die übernächste Generation“, sagt Kranz.</blockquote>
    <p>Der Umbau kostet Geld und Geduld. Ein Teil der Pflanzungen wird über ein Förderprogramm finanziert, das der Waldbesitzerverband auf <a href="https://example.org/wald/foerderung">seiner Website</a> erklärt.</p>
    </article>
    """

    static let windpark = """
    <article>
    <p>Als die ersten Pläne für Windräder auf dem Höhenzug bekannt wurden, rechneten viele mit Protest. Heute drehen sich dort zwölf Anlagen, und die meisten Menschen in den drei Dörfern ringsum sind daran beteiligt.</p>
    <h2>Das Modell</h2>
    <p>Gebaut hat den Park keine Investmentgesellschaft, sondern eine Genossenschaft. Jeder Haushalt in der Umgebung konnte Anteile ab 250 Euro zeichnen.</p>
    <ul>
    <li>1.140 Mitglieder, fast alle aus den Nachbargemeinden</li>
    <li>Vergünstigter Stromtarif für Anwohnende</li>
    <li>Ein fester Betrag pro Jahr für Vereine und Schulen</li>
    </ul>
    <blockquote>„Wenn man selbst Miteigentümer ist, hört man das Rauschen anders“, sagt Genossenschaftsvorstand Peter Lindqvist und lacht.</blockquote>
    <h2>Nicht alle sind überzeugt</h2>
    <p>Eine Bürgerinitiative kritisiert weiter den Schattenwurf und die Zufahrtswege durch den Wald. Die Genossenschaft hat zugesagt, die Anlagen an bestimmten Tagen morgens abzuschalten. Den Jahresbericht gibt es auf der <a href="https://example.org/buergerwind/jahresbericht">Seite der Genossenschaft</a>.</p>
    </article>
    """

    static let farne = """
    <article>
    <p>Botanikerin Lotte Engel bleibt mitten auf dem Weg stehen und kniet sich hin. Zwischen den Buchenstämmen wachsen Farne in dichten Trichtern. Für sie ist das kein Zufall, sondern ein Messwert.</p>
    <h2>Pflanzen als Anzeiger</h2>
    <p>Viele Pflanzen wachsen nur unter ganz bestimmten Bedingungen. Wer sie erkennt, kann daraus ablesen, wie feucht, nährstoffreich oder sauer ein Boden ist – ganz ohne Labor.</p>
    <ul>
    <li>Straußenfarn: feuchter, nährstoffreicher Boden, oft an Bächen</li>
    <li>Waldschachtelhalm: dauerhaft nasse Stellen</li>
    <li>Heidelbeere: saurer, eher armer Boden</li>
    </ul>
    <blockquote>„Ein Wald erzählt einem sehr viel, wenn man nur nach unten schaut“, sagt Engel.</blockquote>
    <p>Wer selbst losziehen will: Eine Bestimmungshilfe mit Bildern bietet das <a href="https://example.org/botanik/zeigerpflanzen">Projekt Zeigerpflanzen</a>.</p>
    </article>
    """

    static let mond = """
    <article>
    <p>Viele, die zum ersten Mal durch ein Teleskop schauen, wählen den Vollmond. Er ist hell, rund und leicht zu finden. Und er ist, ehrlich gesagt, ein bisschen langweilig. Denn bei Vollmond fällt das Sonnenlicht senkrecht auf die Oberfläche – Krater werfen keine Schatten.</p>
    <h2>Die Schattengrenze ist der beste Ort</h2>
    <p>Spannend wird es an der Linie zwischen Tag und Nacht, dem sogenannten Terminator. Dort steht die Sonne flach über dem Mondboden, und schon kleine Erhebungen werfen lange Schatten.</p>
    <h2>So gelingt der erste Abend</h2>
    <ul>
    <li>Ein paar Tage nach Neumond oder um den Halbmond herum beobachten.</li>
    <li>Mit kleiner Vergrößerung beginnen, dann langsam steigern.</li>
    <li>Das Fernrohr eine halbe Stunde vorher nach draußen stellen.</li>
    <li>Eine einfache Mondkarte bereithalten.</li>
    </ul>
    <blockquote>„Der Mond ist das einzige Objekt am Himmel, das man auch mitten in der Stadt in voller Pracht sehen kann“, sagt die Sternwartenleiterin Dr. Elena Voss.</blockquote>
    <p>Unsere Mondkarte zum Ausdrucken gibt es auf der <a href="https://example.org/sternwarte/mondkarte">Seite der Sternwarte</a>.</p>
    </article>
    """

    static let nikosia = """
    <article>
    <p>Um sieben Uhr morgens gehören die Gassen der Altstadt den Katzen, den Bäckern und den wenigen, die früh genug aufgestanden sind. Die Fensterläden sind noch geschlossen, aus einem Hinterhof riecht es nach frischem Sesamkringel.</p>
    <h2>Eine Stadt in Schichten</h2>
    <p>Hinter jeder Ecke wechselt die Zeit. Venezianische Mauern, osmanische Brunnen, Häuser aus der Kolonialzeit und Neubauten stehen dicht beieinander. Wer langsam geht, sieht mehr.</p>
    <ul>
    <li>Früh starten: Bis zehn Uhr ist es angenehm kühl.</li>
    <li>Ohne festen Plan gehen und sich treiben lassen.</li>
    <li>Für den Mittag einen schattigen Innenhof suchen.</li>
    </ul>
    <blockquote>„Die schönsten Ecken findet man, wenn man sich ein bisschen verläuft“, sagt Stadtführerin Anna Theodorou.</blockquote>
    <p>Ein Faltplan der Altstadt mit unseren Lieblingsorten liegt auf der <a href="https://example.org/fernweh/altstadtplan">Seite zu diesem Artikel</a>.</p>
    </article>
    """

    static let blaueStunde = """
    <article>
    <p>Es gibt diesen Moment am Abend, wenn der Himmel noch tiefblau leuchtet, die Laternen aber schon brennen. Fotografen nennen ihn die blaue Stunde. In engen Altstadtgassen dauert er kaum zwanzig Minuten.</p>
    <h2>Warum gerade jetzt</h2>
    <p>Die Läden schließen, die Tagesgäste sind zurück im Bus, und die Fassaden leuchten im Kunstlicht. Plötzlich hört man Schritte auf dem Pflaster.</p>
    <ul>
    <li>Etwa eine halbe Stunde nach Sonnenuntergang da sein.</li>
    <li>Nicht auf den Hauptplatz, sondern in die Seitengassen gehen.</li>
    <li>Das Telefon einmal in der Tasche lassen.</li>
    </ul>
    <blockquote>„Wer abends bleibt, sieht eine ganz andere Stadt als am Tag“, sagt Nachtwächter-Darsteller Georg Lahner.</blockquote>
    <p>Abendführungen bietet das Fremdenverkehrsamt das ganze Jahr über an; Termine stehen im <a href="https://example.org/fernweh/abendfuehrung">Veranstaltungskalender</a>.</p>
    </article>
    """

    static let markt = """
    <article>
    <p>Der Spätsommer ist die großzügigste Zeit auf dem Markt. Die Kisten sind voll, die Preise fallen, und man muss sich eher bremsen als suchen. Aus einem einzigen Einkauf werden bei uns drei Gerichte.</p>
    <h2>Der Einkauf</h2>
    <ul>
    <li>4 kleine Zucchini</li>
    <li>3 Paprika, gelb und rot</li>
    <li>1 Bund Frühlingszwiebeln</li>
    <li>1 Bund Basilikum</li>
    </ul>
    <h2>Erstens: Zucchini aus dem Ofen</h2>
    <p>Längs halbieren, mit Olivenöl und Salz bestreichen, bei 220 Grad zwanzig Minuten backen. Mit Joghurt, Zitrone und Frühlingszwiebeln servieren.</p>
    <h2>Zweitens: Paprika-Nudeln</h2>
    <p>Paprika in Streifen schmoren, bis sie weich und süß sind. Mit Nudeln, Nudelwasser und viel Basilikum vermengen.</p>
    <h2>Drittens: Gemüse-Omelett</h2>
    <p>Die Reste kleinschneiden, kurz anbraten, Eier darüber, Deckel drauf. Fertig.</p>
    <blockquote>„Saisonal kochen heißt vor allem: weniger nachdenken, mehr schmecken“, sagt Marktfrau Gisela Brandt.</blockquote>
    <p>Alle drei Rezepte als Karte zum Ausdrucken gibt es auf <a href="https://example.org/kuechenzettel/spaetsommer">unserer Rezeptseite</a>.</p>
    </article>
    """

    /// Long read (about 1,100 words) for scroll, progress and typography checks.
    static let longread = """
    <article>
    <p>Am ersten Morgen regnet es. Nicht stark, eher ein feiner, hartnäckiger Sprühregen, der sich auf die Jacke legt und nicht mehr verschwindet. Ich stehe am Bahnhof eines kleinen Ortes am Rand der Berge, den Rucksack auf dem Rücken, die Karte in einer Plastikhülle, und frage mich zum ersten Mal, warum ich mir das eigentlich vorgenommen habe. Sieben Tage, sechs Hütten, kein Auto, kein festes Ziel außer der nächsten Unterkunft. Es wird nicht das letzte Mal sein, dass ich mir diese Frage stelle. Aber es wird das letzte Mal sein, dass ich keine Antwort darauf habe.</p>
    <p>Die Idee war simpel. Nach einem Jahr, das sich vor allem in Videokonferenzen, Terminkalendern und Zugverspätungen abgespielt hatte, wollte ich eine Woche lang nichts anderes tun als gehen. Keine Gipfel sammeln, keine Höhenmeter zählen, keine Bestzeiten. Einfach von einem Ort zum nächsten, so wie Menschen es jahrhundertelang getan haben, bevor das Gehen zum Sport wurde.</p>
    <h2>Tag eins: Durch die Wiesen</h2>
    <p>Der erste Abschnitt führt durch breite Talwiesen, auf denen Heustadel stehen wie vergessene Spielzeughäuser. Die Wiesen sind frisch gemäht, es riecht nach Gras und nassem Holz. Nach einer Stunde hört der Regen auf, und über den Bergen reißen die Wolken auf. Ich gehe langsamer, als ich müsste. Niemand wartet auf mich.</p>
    <p>Gegen Mittag sitze ich auf einer Bank am Waldrand und esse das Brot, das ich am Morgen beim Bäcker gekauft habe. Ein älteres Paar kommt vorbei, beide mit Stöcken, beide offensichtlich seit Jahrzehnten gemeinsam unterwegs. Sie grüßen, ich grüße zurück. Mehr Gespräch braucht es nicht. Auf dem Land ist ein Gruß kein Gesprächsangebot, sondern eine Bestätigung: Wir sind beide hier, und das ist gut so.</p>
    <p>Die erste Hütte liegt auf knapp 1.400 Metern, am Ende eines steilen Forstwegs. Die Wirtin stellt mir wortlos einen Tee hin, bevor ich überhaupt gefragt habe. Im Lager schlafen an diesem Abend sieben Menschen. Um neun ist es still.</p>
    <h2>Tag zwei und drei: Der Rhythmus</h2>
    <p>Am zweiten Tag merke ich die Beine, am dritten nicht mehr. Irgendwo zwischen diesen beiden Tagen passiert etwas, das alle beschreiben, die länger zu Fuß unterwegs waren: Der Körper findet einen Rhythmus, und der Kopf folgt ihm. Die Gedanken, die am ersten Tag noch um E-Mails und offene Aufgaben kreisten, werden leiser. Sie verschwinden nicht, aber sie drängeln nicht mehr.</p>
    <p>Ich beginne, auf Dinge zu achten, die ich sonst übersehe. Die Art, wie sich das Licht am Nachmittag verändert. Das Geräusch eines Baches, lange bevor man ihn sieht. Die Kühe, die mich mit der Gelassenheit von Wesen betrachten, die keinen Kalender haben.</p>
    <ul>
    <li>Etappenlänge: zwischen 12 und 19 Kilometern</li>
    <li>Höhenmeter pro Tag: selten mehr als 900</li>
    <li>Gehzeit: fünf bis sieben Stunden mit Pausen</li>
    <li>Gepäck: knapp neun Kilogramm inklusive Wasser</li>
    </ul>
    <p>Am Abend des dritten Tages sitze ich mit einem Paar aus dem Norden am Tisch, das die gleiche Route in umgekehrter Richtung geht. Wir tauschen Tipps aus: wo das Wasser gut ist, welche Hütte den besten Kaiserschmarrn macht, an welcher Abzweigung man sich garantiert verläuft. Es ist ein Gespräch, wie man es nur unterwegs führt – ohne Vorgeschichte, ohne Erwartungen, und trotzdem erstaunlich offen.</p>
    <h2>Tag vier: Der Pass</h2>
    <p>Der vierte Tag ist der anstrengendste. Der Weg führt über einen Pass auf gut 2.000 Metern, der Anstieg ist steil und steinig. Ich gehe früh los, um der Mittagshitze zu entgehen, und bin trotzdem nicht allein. Eine Gruppe Jugendlicher mit einem Lehrer überholt mich fröhlich schwatzend; eine halbe Stunde später überhole ich sie wieder, als sie eine ausgedehnte Pause machen.</p>
    <blockquote>„Das Schönste am Gehen ist, dass man nirgends schneller ankommt, wenn man sich beeilt“, sagt der Lehrer, als wir uns oben auf dem Pass wiedertreffen. Er heißt Matthias und macht diese Tour seit fünfzehn Jahren mit jeder neuen Klasse.</blockquote>
    <p>Oben weht ein kalter Wind. Auf der anderen Seite öffnet sich ein Tal, das ich nur von der Karte kannte. In der Ferne glänzt ein See. Ich setze mich hinter einen Felsen, ziehe die Jacke an und bleibe länger sitzen, als ich geplant hatte. Es gibt Aussichten, die man fotografiert, und solche, die man einfach anschaut. Diese gehört zur zweiten Sorte.</p>
    <h2>Tag fünf: Ruhetag, ungeplant</h2>
    <p>Am fünften Morgen regnet es wieder, diesmal richtig. Die Wirtin der Hütte schaut aus dem Fenster und sagt nur: „Heute nicht.“ Ich bleibe. Es ist der erste Tag seit langem, an dem ich nichts tue. Ich lese, ich schlafe, ich schaue dem Regen zu. Am Nachmittag spiele ich Karten mit zwei Rentnerinnen, die seit vierzig Jahren befreundet sind und jedes Jahr eine Woche in die Berge fahren.</p>
    <p>Sie erzählen von früher, als es noch keine Wetter-Apps gab und man sich auf das Gefühl des Hüttenwirts verlassen musste. „Er hatte fast immer recht“, sagt die eine. „Und wenn nicht, hatten wir wenigstens eine Geschichte“, sagt die andere.</p>
    <h2>Tag sechs: Abstieg ins Grüne</h2>
    <p>Der sechste Tag führt hinunter, durch Lärchenwälder und über Almen, auf denen die letzten Kühe des Sommers grasen. Abwärtsgehen ist anstrengender, als man denkt; die Knie beschweren sich bei jedem Schritt. Aber das Licht ist weich, die Luft nach dem Regen klar, und die Berge stehen so scharf vor dem Himmel, als hätte jemand sie frisch gezeichnet.</p>
    <p>Ich komme an einem kleinen Hof vorbei, an dem ein Schild „Milch, Käse, Eier – bitte bedienen Sie sich“ verspricht. In einer Holzkiste liegt eine Kasse aus Blech, daneben ein Heft, in das man schreiben kann, was man genommen hat. Ich nehme ein Stück Bergkäse und lege das Geld in die Kasse. Es ist eines der kleinen Erlebnisse, die man auf keiner Reise planen kann.</p>
    <h2>Tag sieben: Ankommen</h2>
    <p>Am letzten Tag gehe ich die letzten zwölf Kilometer zurück ins Tal, zu einem Bahnhof, der fast genauso aussieht wie der, an dem ich losgegangen bin. Es ist Sonntag, die Wiesen sind voller Spaziergänger, Familien mit Kinderwagen, Hunde, Radfahrer. Ich bin plötzlich wieder einer von vielen.</p>
    <p>Im Zug schaue ich aus dem Fenster und versuche zu verstehen, was in dieser Woche passiert ist. Es ist nichts Spektakuläres gewesen. Kein Gipfel, kein Abenteuer, keine Gefahr. Nur Gehen, Essen, Schlafen, Schauen. Und doch fühlt es sich an, als hätte jemand die Lautstärke der Welt neu eingestellt.</p>
    <h2>Was bleibt</h2>
    <ul>
    <li>Gehen ist kein Sport, sondern eine Art, die Welt in der richtigen Geschwindigkeit zu sehen.</li>
    <li>Die besten Gespräche finden an Hüttentischen statt, nicht in Konferenzräumen.</li>
    <li>Ein ungeplanter Ruhetag ist kein verlorener Tag.</li>
    <li>Neun Kilogramm Gepäck sind genug. Acht wären besser gewesen.</li>
    </ul>
    <p>Wer die Route nachgehen will: Wir haben die Etappen, Hütten und Abzweigungen auf einer <a href="https://example.org/fernweh/huettenweg">Übersichtskarte</a> zusammengestellt. Und wer am ersten Morgen im Regen steht und sich fragt, warum er das eigentlich macht: Die Antwort kommt. Spätestens am dritten Tag.</p>
    </article>
    """
}

#endif
