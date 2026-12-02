import SwiftUI

// MARK: - FAQ Section

struct FAQSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text(title)
                .font(DesignTokens.Typography.label)
                .fontWeight(.semibold)

            content()
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: false)
    }
}

// MARK: - FAQ Item

struct FAQItem: View {
    let question: LocalizedStringKey
    let answer: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(question)
                .font(DesignTokens.Typography.caption)
                .fontWeight(.medium)

            Text(answer)
                .font(DesignTokens.Typography.smallCaption)
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Support FAQ View

struct SupportFAQView: View {
    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    // Erste Schritte
                    FAQSection(title: "Erste Schritte") {
                        FAQItem(
                            question: "Wie füge ich einen Feed hinzu?",
                            answer: "Tippe auf das \"+\" Symbol im Feeds-Tab. Gib die RSS- oder Atom-Feed-URL ein und tippe auf Hinzufügen. Wave unterstützt RSS-Autodiscovery — du kannst auch eine Website-URL eingeben und die App findet den Feed automatisch."
                        )
                        FAQItem(
                            question: "Welche Feed-Formate werden unterstützt?",
                            answer: "Wave unterstützt RSS 2.0 und Atom-Feeds. Die meisten Blogs, Nachrichtenseiten und Podcasts bieten Feeds in einem dieser Formate."
                        )
                        FAQItem(
                            question: "Wie starte ich schnell?",
                            answer: "Beim Onboarding bietet Wave 120 kuratierte Feed-Empfehlungen nach Kategorien (Technologie, Nachrichten, Wissenschaft, etc.). Du kannst Feeds mit einem Tipp abonnieren."
                        )
                        FAQItem(
                            question: "Wie importiere ich Feeds aus einem anderen Reader?",
                            answer: "Gehe zu Einstellungen → Import/Export und wähle eine OPML-Datei. OPML ist das Standardformat für RSS-Feed-Listen. Die meisten Reader (Feedly, Inoreader, NetNewsWire, etc.) können deine Abonnements als OPML exportieren."
                        )
                        FAQItem(
                            question: "Wie exportiere ich meine Feeds?",
                            answer: "Gehe zu Einstellungen → Import/Export und tippe auf Exportieren. Das erzeugt eine OPML-Datei, die du speichern oder mit jedem anderen RSS-Reader teilen kannst."
                        )
                    }

                    // Lesen
                    FAQSection(title: "Lesen") {
                        FAQItem(
                            question: "Was ist Auto ReaderView?",
                            answer: "Viele RSS-Feeds enthalten nur eine Zusammenfassung. Auto ReaderView holt den vollständigen Artikelinhalt, damit du ihn in Wave lesen kannst, ohne einen Browser zu öffnen."
                        )
                        FAQItem(
                            question: "Wie aktiviere ich Auto-Extraktion für einen Feed?",
                            answer: "Halte einen Feed lange gedrückt und wähle «Vollständigen Inhalt automatisch extrahieren» aus dem Kontextmenü. Alle neuen Artikel dieses Feeds werden dann automatisch extrahiert."
                        )
                        FAQItem(
                            question: "Was ist «Weiterlesen»?",
                            answer: "Wave merkt sich deine Scroll-Position in Artikeln. Wenn du einen Artikel verlässt, bevor du fertig bist, erscheint er im «Weiterlesen»-Bereich oben im Home-Tab. Der Lesefortschritt bleibt lokal auf diesem Gerät."
                        )
                        FAQItem(
                            question: "Was ist der Unterschied zwischen Später lesen und Favoriten?",
                            answer: "Später lesen ist eine temporäre Warteschlange für Artikel, die du bald lesen möchtest. Favoriten sind dauerhafte Lesezeichen — sie bleiben gespeichert, bis du sie entfernst. Beide sind im Gespeichert-Tab erreichbar."
                        )
                        FAQItem(
                            question: "Wie passe ich den Reader an?",
                            answer: "Gehe zu Einstellungen → Reader, um Schriftgröße und Leseeinstellungen anzupassen."
                        )
                    }

                    // Organisation
                    FAQSection(title: "Organisation") {
                        FAQItem(
                            question: "Wie erstelle ich Ordner?",
                            answer: "Tippe auf das Ordner-Symbol in der Feeds-Tab-Toolbar oder gehe zu Einstellungen → Ordner verwalten. Du kannst dem Ordner einen Namen und eine Farbe zuweisen."
                        )
                        FAQItem(
                            question: "Wie verschiebe ich einen Feed in einen Ordner?",
                            answer: "Ziehe einen Feed per Drag & Drop auf einen Ordner im Feeds-Tab. Alternativ halte einen Feed lange gedrückt und wähle «In Ordner verschieben» aus dem Kontextmenü."
                        )
                        FAQItem(
                            question: "Kann ich Feeds neu anordnen?",
                            answer: "Ja. Nutze Drag & Drop im Feeds-Tab, um deine Feeds neu anzuordnen. Du kannst Feeds auch in Einstellungen → Feeds verwalten neu sortieren."
                        )
                        FAQItem(
                            question: "Kann ich Ordner neu anordnen?",
                            answer: "Ja. Ordner können im Feeds-Tab neu angeordnet werden."
                        )
                        FAQItem(
                            question: "Wie bestimme ich, welche Feeds im Home-Tab erscheinen?",
                            answer: "Jeder Feed hat einen «Im Home anzeigen»-Schalter. Halte einen Feed lange gedrückt und deaktiviere ihn, um den Feed im Home-Tab auszublenden."
                        )
                    }

                    // Suche
                    FAQSection(title: "Suche") {
                        FAQItem(
                            question: "Wie funktioniert die Suche?",
                            answer: "Tippe auf das Suchsymbol im Home-Tab. Wave durchsucht Artikeltitel und Inhalte mit Live-Ergebnissen während du tippst."
                        )
                    }

                    // iCloud & Sync
                    FAQSection(title: "iCloud & Synchronisierung") {
                        FAQItem(
                            question: "Synchronisiert Wave über Geräte hinweg?",
                            answer: "Ja, sobald dein Profil mit Apple verknüpft ist. Dann synchronisiert Wave Feeds und Ordner über Apple CloudKit."
                        )
                        FAQItem(
                            question: "Kann ich Wave ohne iCloud nutzen?",
                            answer: "Ja. Wave funktioniert vollständig offline und lokal. iCloud-Synchronisierung ist optional."
                        )
                        FAQItem(
                            question: "Was macht «Jetzt synchronisieren»?",
                            answer: "Die Aktion stößt eine sichere Synchronisierungs-Prüfung für Feeds und Ordner an. Es werden keine iCloud-Daten gelöscht und keine Sync-Richtung erzwungen."
                        )
                    }

                    // Sign in with Apple
                    FAQSection(title: "Mit Apple anmelden") {
                        FAQItem(
                            question: "Muss ich mich anmelden?",
                            answer: "Nein. Du kannst Wave lokal ohne Apple-Link nutzen. Wenn du dich mit Apple verknüpfst, wird damit der Feed-/Ordner-Sync freigeschaltet."
                        )
                    }

                    // Hintergrundaktualisierung
                    FAQSection(title: "Hintergrundaktualisierung") {
                        FAQItem(
                            question: "Aktualisiert Wave Feeds im Hintergrund?",
                            answer: "Ja. Die Hintergrundaktualisierung ist standardmäßig aktiviert. Wave aktualisiert deine Feeds regelmäßig, auch wenn die App nicht geöffnet ist. Du kannst dies in Einstellungen → Home-Tab umschalten."
                        )
                    }

                    // Problemlösung
                    FAQSection(title: "Problemlösung") {
                        FAQItem(
                            question: "Ein Feed lädt nicht. Was soll ich tun?",
                            answer: "Prüfe ob die Feed-URL korrekt ist und im Browser funktioniert. Stelle sicher, dass du eine Internetverbindung hast. Versuche den Feed zu entfernen und neu hinzuzufügen. Manche Feeds können vorübergehend vom Anbieter nicht erreichbar sein."
                        )
                        FAQItem(
                            question: "Artikel erscheinen abgeschnitten.",
                            answer: "Aktiviere Auto ReaderView für diesen Feed. Dies holt den vollständigen Artikel direkt von der Website."
                        )
                        FAQItem(
                            question: "Das Ungelesen-Badge wird nicht angezeigt.",
                            answer: "Prüfe in Einstellungen → Home-Tab, ob «Ungelesen-Badge» aktiviert ist."
                        )
                        FAQItem(
                            question: "Wie lösche ich einen Feed?",
                            answer: "Wische im Feeds-Tab nach links auf dem Feed oder gehe zu Einstellungen → Feeds verwalten und nutze die Lösch-Option."
                        )
                        FAQItem(
                            question: "Wie lösche ich meinen Account?",
                            answer: "Gehe zu Einstellungen → ganz nach unten scrollen → Account löschen. Dadurch werden alle lokalen Daten entfernt."
                        )
                    }

                    // Datenschutz
                    FAQSection(title: "Datenschutz & Daten") {
                        FAQItem(
                            question: "Sammelt Wave meine Daten?",
                            answer: "Nein. Wave ist eine lokal-orientierte App. Alle Daten bleiben auf deinem Gerät (und in deiner privaten iCloud, falls aktiviert). Wir sammeln keine Analysen, Tracking-Daten oder persönliche Informationen."
                        )
                        FAQItem(
                            question: "Was passiert, wenn ich die App lösche?",
                            answer: "Alle lokal gespeicherten Daten werden entfernt. Über iCloud synchronisierte Feeds und Ordner bleiben in deinem iCloud-Account und werden nach erneuter Apple-Verknüpfung wieder eingelesen."
                        )
                    }

                    // Kontakt
                    PolicySection(title: "Kontakt & Support") {
                        Link(destination: URL(string: "https://buildingvibes.de/wave/support")!) {
                            HStack {
                                Image(systemName: "envelope")
                                Text("Support kontaktieren")
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Hilfe & FAQ")
    }
}
