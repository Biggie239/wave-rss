import SwiftUI

struct PrivacyPolicyView: View {
    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    // Übersicht
                    PolicySection(title: "Übersicht") {
                        Text("Wave Reader ist ein lokal-orientierter RSS-Feed-Reader für iOS. Deine Privatsphäre steht im Mittelpunkt dieser App. Wave sammelt, speichert oder überträgt keine persönlichen Daten an externe Server.")
                    }

                    // Datensammlung
                    PolicySection(title: "Datensammlung") {
                        Text("Wave sammelt keine persönlichen Daten.")
                            .fontWeight(.medium)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Wir sammeln nicht:")
                                .padding(.top, 4)
                            BulletPoint("Nutzungsanalysen oder Tracking-Daten")
                            BulletPoint("Geräte-IDs oder Werbe-IDs")
                            BulletPoint("Standortdaten")
                            BulletPoint("Browserverlauf oder Lesegewohnheiten")
                            BulletPoint("Absturzberichte oder Diagnosen")
                        }
                    }

                    // Datenspeicherung
                    PolicySection(title: "Datenspeicherung") {
                        Text("Alle App-Daten werden lokal auf deinem Gerät gespeichert und optional über iCloud synchronisiert:")
                        BulletPoint("Feed-Abonnements")
                        BulletPoint("Artikel (für Offline-Lesen)")
                        BulletPoint("Leseeinstellungen")
                        BulletPoint("Ordner und Organisation")
                        BulletPoint("Lesefortschritt (Scroll-Positionen)")
                        BulletPoint("Profilinformationen (optional)")
                    }

                    // iCloud Sync
                    PolicySection(title: "iCloud-Synchronisierung") {
                        Text("Wenn dein Profil mit Apple verknüpft ist, nutzt Wave Apple CloudKit zur Synchronisierung:")
                            .padding(.bottom, 4)
                        BulletPoint("Feed-Abonnements")
                        BulletPoint("Ordner und Organisation")
                        BulletPoint("Feed-Reihenfolge und Home-Anzeige")

                        Text("Artikel, Lesefortschritt, Profildaten und App-Einstellungen bleiben lokal auf dem Gerät.")
                            .padding(.top, 8)
                    }

                    // Sign in with Apple
                    PolicySection(title: "Mit Apple anmelden") {
                        Text("Wave unterstützt optionales «Mit Apple anmelden» beim Onboarding. Dabei gilt:")
                            .padding(.bottom, 4)
                        BulletPoint("Deine Apple-ID-E-Mail und dein Anzeigename werden nur lokal auf deinem Gerät gespeichert")
                        BulletPoint("Wir erhalten oder speichern deine Apple-ID-Anmeldedaten auf keinem Server")
                        BulletPoint("Du kannst «Mit Apple anmelden» überspringen und die App lokal als Gast nutzen")
                    }

                    // Netzwerkaktivität
                    PolicySection(title: "Netzwerkaktivität") {
                        Text("Wave verbindet sich mit dem Internet nur für:")
                            .padding(.bottom, 4)
                        BulletPoint("RSS/Atom-Feeds abrufen")
                        BulletPoint("Artikel-Inhalte laden (ReaderView)")
                        BulletPoint("Feed-Icons laden")
                        BulletPoint("iCloud-Synchronisierung (falls aktiviert)")
                        BulletPoint("Hintergrundaktualisierung (falls aktiviert)")

                        Text("Wave sendet keine Daten über dich oder deine Lesegewohnheiten an Server von uns.")
                            .padding(.top, 8)
                            .fontWeight(.medium)
                    }

                    // Drittanbieter
                    PolicySection(title: "Drittanbieter-Dienste") {
                        BulletPoint("Apple iCloud (CloudKit) — Für optionale Datensynchronisierung")
                        BulletPoint("Mit Apple anmelden — Für optionale Authentifizierung")

                        Text("Wave integriert keine Analyse-, Werbe- oder Tracking-Dienste von Drittanbietern.")
                            .padding(.top, 8)
                            .fontWeight(.medium)
                    }

                    // OPML
                    PolicySection(title: "OPML Import/Export") {
                        Text("Beim Import oder Export von OPML-Dateien werden diese vollständig auf deinem Gerät verarbeitet. Es werden keine Feed-Daten an externe Server gesendet.")
                    }

                    // Kinder
                    PolicySection(title: "Datenschutz für Kinder") {
                        Text("Wave sammelt keine Daten von Nutzern, einschließlich Kindern unter 13 Jahren. Die App ist ab 4+ freigegeben und für alle Altersgruppen sicher.")
                    }

                    // Kontakt
                    PolicySection(title: "Kontakt") {
                        Link(destination: URL(string: "https://buildingvibes.de/wave/support")!) {
                            HStack {
                                Image(systemName: "envelope")
                                Text("buildingvibes.de/wave/support")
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
        .navigationTitle("Datenschutz")
    }
}
