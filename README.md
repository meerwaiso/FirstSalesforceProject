<!-- ERZEUGT AUS docs/RELEASE-NOTES.md — NICHT VON HAND BEARBEITEN.
     Neu erzeugen mit: scripts/build-readme.sh -->

# FirstSalesforceProject

Salesforce-Entwicklung mit einem Team aus fuenf Agenten — PO, Architekt,
Developer, Tester, DevOps.

| Wohin | Wofuer |
|---|---|
| [`AGENTS.md`](AGENTS.md) | die Regeln, nach denen alle fuenf arbeiten |
| [`scripts/README.md`](scripts/README.md) | welche Werkzeuge es gibt und wer sie aufruft |
| [`docs/`](docs/) | Design-Dokumente je Ticket |
| [`force-app/`](force-app/) | die Salesforce-Metadaten |

Aufsetzen, CLI-Befehle und Projektstruktur stehen in der
[Salesforce-DX-Dokumentation](https://developer.salesforce.com/tools/salesforcecli).

---

# Release Notes

Was in der Prod-Org angekommen ist — neueste Auslieferung oben.

> **Wer schreibt hier und wann:** Der PO, sobald DevOps ein gruenes Prod-Deploy
> meldet, vor dem Schliessen des Tickets. Ein Eintrag belegt, dass etwas **live**
> ist — nicht, dass es fertig ist. Ein Ticket, das nie in Produktion ankam,
> bekommt keinen Eintrag.
>
> **Geschrieben fuer die Person, die das Feature angefordert hat.** Sie weiss,
> was sie wollte; sie weiss nicht, was ein Permission Set ist. Vier Punkte je
> Eintrag: was sich aendert, wo man es sieht, was bewusst fehlt, und die
> Deploy-ID als Beleg.

---

<!-- Neue Eintraege hier oben einfuegen, direkt unter dieser Zeile. -->

## 01.01.2027 — Buendel-Release: Kunden-Trainingsverwaltung (SCRUM-574 bis SCRUM-578, SCRUM-580, SCRUM-581, SCRUM-582) + Bestellnummern-Pflicht (SCRUM-571, SCRUM-572) + Aussprache-Hinweis (SCRUM-573) + Trigger-CPU-Fix (SCRUM-570)

**Was sich aendert (je Ticket)**
- **SCRUM-570 (nur Performance):** Trigger-Kette bei Duplikatpruefung optimiert — der 2001er-Bulk-Insert sprengt das CPU-Limit nicht mehr; keine Nutzer-Aenderung.
- **SCRUM-571 Bestellnummern-Pflicht:** Kunde kann als „Bestellnummer Pflicht" gekennzeichnet werden; bei solchen Kunden wird die Kunden-Bestellnummer auf der Chance (Won) Pflicht, mit Status-Anzeige. Report „Chancen Bestellnummer fehlt" (Sales) listet offene Chancen ohne Bestellnummer.
- **SCRUM-572 (Bugfix):** derselbe Report verbirgt keine offenen Chancen mehr mit CloseDate ausserhalb des aktuellen Quarter-Defaults (expliziter Zeitfilter 2000–2099).
- **SCRUM-573 Aussprache-Hinweis:** Kontakt hat ein optionales Feld „Aussprache-Hinweis" (sichtbar/bearbeitbar nur mit Permission Set).
- **SCRUM-574 Kurskatalog:** neue Objekte Kurs, Kurstermin, Kurs-Trainer, Kurs-Geraetemodell mit Kapazitaets-/Mindestteilnehmer-/Gueltigkeits-Validierungen; Tabs Kurs und Kurstermin.
- **SCRUM-575 Buchungen:** Buchung von Kursplaetzen mit FIFO-Warteliste und automatischer Platz-Nachrueckung bei Storno; Benachrichtigung an Buchende und Kontoeigentuemer.
- **SCRUM-576 Stornogebuehren:** konfigurierbare Gebuehren-Policy (Stufen Free/Half/Full in Arbeitstagen), Gebuehren-Snapshot je Storno, Manager-Waiver mit Pflicht-Grund.
- **SCRUM-577 Viabilitaet:** nachtlicher Check (05:00) — unterschreitet ein Kurstermin das Minimum, wird der Kontoeigentuemer benachrichtigt; nach Storno kann umbucht werden (Rebooking).
- **SCRUM-578 Teilnahmemeldung:** Teilnahme je Kurstermin (angetreten/Ergebnis/Korrektur mit Grund) und Qualifikationsverwaltung je Kontakt+Geraetemodell mit Gueltigkeit; nachtlicher Abgleich (05:30) haelt die Sicht-Shares beim Kontoeigentumer-Wechsel aktuell (inkl. SCRUM-584-Fix: Same-Account-Owner-Wechsel folgt jetzt ebenfalls).
- **SCRUM-580 Qualifikations-Uebersicht:** neue Uebersicht pro Account (LWC auf der Account-Seite) plus nachtlicher Ablauf-Erinnerung (05:15) an den Kontoeigentumer, wenn Qualifikationen in 3 Monaten ablaufen.
- **SCRUM-581 Monatsreport:** Tab „Monatsreport" (LWC) fuer die Geschaeftsfuehrung: Fill Rate je Termin/Kurs, No-Show-Zaehler, Trainings-Umsatz getrennt von Gebuehren, Gap-Liste.
- **SCRUM-582 Historien-Migration:** Batch + Fixture-StaticResources fuer den Import historischer Kurs-Teilnahmen (~6000 Zeilen); reminders/notifications fuer alte Termine unterdrueckt, Re-Run idempotent.

**Wo man es sieht**
- Neue Tabs: Kurs, Kurstermin, Buchung, Stornogebuehr, Teilnahme, Qualifikation, Training Fee Policy, Monatsreport.
- Account-Seite: Qualifikations-Uebersicht (580); Kontakt-Seite: Aussprache-Hinweis (573); Chance: Bestellnummer-Felder (571).
- Reports im Ordner „Sales": Chancen_Bestellnummer_Fehlt (571/572).
- Geplante Jobs in Prod als WAITING verifiziert: 05:00 Viabilitaet (577), 05:15 Ablauf-Erinnerung (580), 05:30 Employer-Change-Abgleich (578/584).
- Permission Sets: 11 neue (SCRUM571_Bestellnummer, SCRUM573_PronunciationHint, SCRUM574_Training_Management/Viewer, SCRUM575_Booking_Staff/Viewer, SCRUM576_Fee_Management/Viewer, SCRUM577_Viability_Control, SCRUM578_Training_Results, SCRUM581_Management_Report) + geaendertes Agent_Field_Access — alle an beide Prod-Nutzer zugewiesen (Read-back 22/22).

**Was bewusst fehlt**
- Der echte 582-Migrationslauf (6000 Zeilen) ist NICHT Teil dieses Deploys: die StaticResources im Buendel sind Fixtures; der Prod-Lauf braucht echte Daten + Storage-Headroom-Check (Tester-Befund 01.01.) und folgt als separater Release-Org-Step.
- Lightning-Platzierung (App-Navigation) der neuen Objekte: Tabs sind deployt, die Platzierung in der App folgt dem Haus-Muster (nicht in Source Control).

**Belege**
- Validierung 0Afg500000IFfGbCAL: Succeeded, Tests 198/198 (30 Klassen, RunSpecifiedTests), 0 Fehler; Quick Deploy: Succeeded, 261/261 Komponenten; Read-back: 47 ApexClass + 8 ApexTrigger body-identisch zum Repo (Commit 296e644).
- Lauf 1 (0Afg500000IFeE5CAL) failed NUR wegen 75%-Coverage-Regel fuer CustomerDuplicateService (570-Delta, 37,3 % durch Buendel-Tests) — behoben durch Erweiterung der Testliste um die 497/520/523/529/539/547/VisitInfo-Regressionklassen; keine Komponenten- oder Test-Fehler in beiden Laeufen.
- Bundel-Basis: Commit 296e644 (Tag release/2027-01-01-buendel), Manifest release-2027-01-01-buendel.xml (173 Member, alle source-backed).
- Drift-Gate-Nachtlauf 01.01. (Run 53117535451) war rot wegen SCRUM417OpenOpportunityHistoryTest.purePredicate_pastMonth_openAtMonthEnd — Kalender-Bug im Alt-Test (hart auf „Januar = vergangener Monat" verankert), 0 Komponenten-Fehler; unabhaengig von diesem Buendel, User hat den Release freigegeben.

## 27.12.2026 — Buendel-Release: Product Recall, Einsatzplanung fuer Servicetechniker, Ersatzteilverwaltung (SCRUM-564, SCRUM-565, SCRUM-566) + Layout-/Related-List-Fixes (SCRUM-567, SCRUM-568) + Duplikatregeln-Testfix (SCRUM-569)

**Was sich aendert (je Ticket)**
- **SCRUM-564 Product Recall:** Neue Objekt-Kette fuer Geraete-Recalls: gelieferter Geraete-Register pro Kunde, Recall mit Genehmigungs-Kette (QM-Leiter gibt frei), betroffene Geraete, Aufloesung pro Geraet (mit Korrektur-Historie) und Kundenkontakt-Erfassung; jeder Korrektur-Schritt wird unveraenderlich protokolliert. Auf dem Account das Kennzeichen „Gefaehrlicher Recall aktiv", auf dem Fall die Recall-Gefahr-Anzeige; neue Recall-Uebersicht (eigener Tab) und ein Recall-Panel auf der Fall-Seite. Taeglich 07:00 laeuft ein Deadline-Batch, der offene Recall-Kunden fristgerecht benachrichtigt und eskaliert.
- **SCRUM-565 Einsatzplanung fuer Servicetechniker:** Neue Objekt-Kette „Technikerbesuch" (Einsatz) mit Planungsseite (Techniker-Vorschlaege nach Qualifikation und Verfuegbarkeit), SLA-Endtermin und einem nachtlichen Batch (01:30) fuer SLA- und Qualifikations-Warnungen; Historie und Korrekturen je Besuch werden nachgefuehrt. Neuer Tab „Meine Einsaetze" fuer Techniker; die Disposition sieht alle Einsaetze.
- **SCRUM-566 Ersatzteilverwaltung:** Lagerbestand pro Ersatzteil ueber Bewegungen (Einlagern/Auslagern/Umbuchen), Reservierung von Teilen fuer Einsatztermine, Verbrauchserfassung je Einsatz, Inventur mit Freigabe durch die Serviceleitung, plus Lagerberichte (Lagerwert, Bewegungshistorie, meistverbaute Teile, fehlende Teile je Einsatz).
- **SCRUM-567 (Bugfix):** Die Record-Layouts der neuen Ersatzteil-Objekte zeigen jetzt alle Felder — der Nachfolger-Hinweis (Auslauf-Teil) auf der Ersatzteil-Seite ist sichtbar.
- **SCRUM-568 (Bugfix):** UI-Pfad von Geraet zu verbauten Teilen: die Delivered-Device-Seite listet die Einsaetze, die das Geraet benutzt hat; die Einsatz-Seite listet die verbauten Teile.
- **SCRUM-569 (nur Tests):** Test-Fixtures von den aktiven Duplikatregeln geloest — keine Nutzer-Aenderung; haelt die nachtliche Prod-Pruefung gruen.

**Wo man es sieht**
- Neue Tabs: Recall, Meine Einsaetze, Ersatzteil, Inventur, Lagerbestand (Objektansichten mit den Layouts von 567).
- Fall-Seite: Recall-Panel; Account-Seite: Recall-Kennzeichen; Delivered-Device-/Einsatz-Seiten: verwandte Listen (568).
- Reports im Ordner „Service": drei Einsatz-Reports (Monatsuebersicht, Neuplanung, Absagegruende) + sechs Ersatzteil-/Lager-Reports.
- Geplante Jobs: taeglich 07:00 (Recall-Deadlines) und taeglich 01:30 (Einsatz-SLA/Warnungen) — in Prod als WAITING verifiziert.
- Permission Sets: 18 neue Rollen-PS (Recall/Einsatz/Ersatzteil je Rolle), jeweils beiden Org-Usern zugewiesen.

**Was bewusst fehlt**
- Der Feiertagskalender (Feiertag__c) ist leer — Deadline-/SLA-Batches behandeln bis zur Pflege alle Tage als Werkstage (offene Daten-Entscheidung: wer pflegt, welches Bundesland).
- Oeffentliche Gruppen fuer Lager-/Techniker-/Dispositions-Rollen: nicht angelegt (Zwei-User-Org; die PS tragen den Zugriff).
- Report-Level-Sharing: der Ordner „Service" ist fuer Meerwais Osmani freigegeben (View) — Einzel-Shares je Report waeren redundant.

**Belege**
- Deploy 0Afg500000I6oe5CAB: Validierung RunSpecifiedTests 110/110 Tests, Quick Deploy 373/373 Komponenten, Read-back 50 Klassen + 18 Trigger buchstabengleich zum Repo.
- Bundle-Basis: Commit 8076bc6 (Tag release/2026-12-27-buendel), enthaelt den von dir genehmigten FlexiPage-Fix fuer 564 (Prod lehnte die Property „label" am Tabset ab; Shape ohne label war im selben Paket bewiesen).
- SCRUM-530 war bereits live in Prod (gemessen 27.12.: Klassen-Body identisch zum Repo, Klassen-LAST_MODIFIED 15.12.) — nicht Teil dieses Deploys.

## 25.12.2026 — Buendel-Release: Referenzkunden, Besuchsinformation, Gutmachungs-Geste, Rahmenvertraege (SCRUM-555, SCRUM-560, SCRUM-561, SCRUM-562) + tmpVar1-Fix der Follow-up-Ueberwachung (SCRUM-563)

**Was sich aendert (je Ticket)**
- **SCRUM-555 Referenzkunden:** Der Account traegt jetzt eine Referenz-Kennzeichnung (Ist-Referenzkunde, Referenzart, Ansprechpartner Name/Telefon/Email, Zustimmung gueltig bis, Widerruf, Nutzungszahlen). Neue Objekt-Reihe "Referenzanfrage" (Zustimmung erfassen, anfragen, auswerten) mit eigenem Tab, zwei List Views und dem neuen Account-Panel. Zwei Reports: Referenznutzung pro Quartal und "nie angefragte Referenzkunden" (eigener Report-Typ, weil der Standard-Typ AccountList die Referenz-Felder nicht exposet).
- **SCRUM-560 Besuchsinformation:** Sechs Besuch-Felder auf dem Account (Anmeldung erforderlich, Ansprechpartner, Schutzausruestung, Ankunftshinweis, Aenderung am/von). Eine Validierungsregel blockiert Anmeldungen ohne Ansprechpartner. Report "Kunden mit Anmeldepflicht".
- **SCRUM-561 Gutmachungs-Geste:** Neues Objekt Goodwill_Geste (Fall- und Kundenbezug,Typ, Wert in Euro, Grund, Zusage-/Freigabe-/Erledigungsdatum, Status, Ueberfaellig-Flag) mit Tab, Ueberfaellig-ListView, Freigabe-Kette (Handler/Batch/Scheduler) und Monatsreport.
- **SCRUM-562 Rahmenvertraege:** Zugesagtes Jahresvolumen und Discount-Level werden automatisch erfasst und verfolgt: neue Felder auf Rahmenvertrag (Volumen EUR, erreichtetes Volumen, gueltiger Rabattsatz, Gefaehrdung), drei neue Objekte (Stufe, Ausnahme, Historie), Warn-/Erneuerungs-Batches mit konfigurierbaren Schwellen (Custom Metadata), Report "Rahmenvertraege Uebersicht".
- **SCRUM-563 (Bugfix):** Die Follow-up-Ueberwachung (SCRUM-459-Kette) lief beim Aenderung eines Opportunity-Betrags in Test-/Automationskontexten in eine "Variable does not exist: tmpVar1"-Exception — die Inline-SOQL im For-Each-Header wurde aus dem Header gezogen. Live-Verhalten der Nachfass-Liste bleibt wie bisher.

**Wo man es sieht**
- Account-Detail/ Bearbeiten: Referenz- und Besuch-Felder; neues Panel "Referenzkunden".
- Neues Tab "Goodwill Geste" bzw. Objektansicht; Rahmenvertrag-Detail mit neuen Volumen-/Level-Feldern und Historie.
- Reports im Ordner "Sales" (555: zwei, 560: einer, 562: einer) bzw. "Service" (561: Monatsuebersicht).
- Berechtigungen: 11 neue Permission Sets (4x SCRUM555, 1x SCRUM560, 4x SCRUM561, 2x SCRUM562), alle an beide Prod-Nutzer zugewiesen.

**Gemessen in der Prod-Org am 25.12.2026 (DevOps)**
- Gebuendelter Deploy: Validierung 0Afg500000I3GU5CAN (RunSpecifiedTests, 16 Testklassen): Succeeded, 110/110 Tests, 0 Fehler; Quick Deploy derselben Job-Id: Succeeded, 162/162 Komponenten. (Vorlauf 0Afg500000I3FY1CAN scheiterte an einem fehlenden ReportType-Member im Manifest — im Repo war die Datei vorhanden, nur die Manifest-Zeile fehlte; vor dem erneuten Lauf ergaenzt.)
- Read-back: alle 41 ApexClass- und 8 ApexTrigger-Bodies identisch zum Repo-Stand (Tooling-Query).
- Permission Sets: 22/22 PermissionSetAssignment-Zeilen (11 PS je 2 Nutzer: devops-agent@cline.de, Meerwais Osmani) per Query bestaetigt; Agent_Field_Access war bereits beiden zugewiesen.
- Nachtlicher Prod-Org Drift Gate Run 51755350186 (master): success, 59 min — vor dem Release gruen.
- Release-Tag release/2026-12-25-buendel zeigt auf 3d4b987 (master-Stand des Buendels).

**Was bewusst nicht darin ist**
- SCRUM-555: die temporären Probe-Klassen aus Phase 6b (ProbeWS/ProbeWSShared/Probe555Share) liegen nicht in master und wurden deshalb nicht deployt — ihre Member sind ueber Phase 2/6 abgedeckt.
- SCRUM-563: die Diag-Klasse SCRUM563DiagOldPatternTest bleibt als Messung bestehen (Tester-Falsifikation) — sie lief in der Validierung gruene mit (Teil der 110/110) und ist im Deploy enthalten.

**Deploy-ID**
Validierung + Quick Deploy 0Afg500000I3GU5CAN (162/162, 110/110 Tests). Details: docs/SCRUM-555-563-buendel-release-notizen.md und die Ticket-Kommentare vom 25.12.2026.

---

## 16.12.2026 — Abloesung der alten Newsletter-Consent: Legacy-Checkbox und Alt-Artefakte entfernt, die neue Marketing-Einwilligung ist jetzt die einzige Quelle (SCRUM-533)

**Was sich aendert**
- Die alte Newsletter-Consent-Funktion aus SCRUM-359 ist aus den Orgs entfernt: die Legacy-Checkbox "Newsletter Consent" auf dem Kontakt, ihr Datumsfeld, zwei alte Validierungsregeln und das alte Permission Set. Sie war ein zweites, paralleles Ja/Nein-Zeichen fuer dieselbe Geschaeftsfrage — damit eine zweite Quelle der Wahrheit.
- Die neue Marketing-Einwilligung (SCRUM-531, am 16.12. ausgeliefert) ist jetzt die einzige Quelle: Status, Datum, Quelle, 24-Monats-Ablauf, Widerrufsschutz und Audit-Trail liegen an einer Stelle.
- Es gehen keine Einwilligungsdaten verloren: In Prod gab es keine Legacy-Datensaetze (die Alt-Checkbox war dort leer), alle relevanten Daten haengen bereits am neuen System. Die vier Alt-Datensaetze in der Test-Org wurden zuvor gesichert (DSGVO-Export) und nicht migriert.

**Wo man es sieht**
- Kontakt-Detail- und Bearbeiten-Seite: die alte "Newsletter Consent"-Checkbox ist nicht mehr sichtbar — nur noch die vier neuen Einwilligung-Felder (Status, Datum, Quelle, laeuft ab am) aus SCRUM-531.
- Ueberall sonst aendert sich nichts: 30-Tage-Verlaengerungsliste, Auto-Ablauf und Audit-Trail kommen unveraendert vom neuen System.

**Gemessen in der Prod-Org am 16.12.2026 (eigene Readbacks nach der Loeschung)**
- Prod-Loesch-Deploy 0Afg500000Hr5cTCAR (vom Auftraggeber ausgefuehrt): Succeeded, 11/11 Komponenten, 13/13 Tests, 0 Fehler, completed 13:48:24 UTC.
- Eigener Prod-Readback (PO): Legacy-Feld NewsletterConsent__c -> "No such column" (weg); altes Permission Set SCRUM359_NewsletterConsent -> 0; die vier Alt-Apex-Klassen -> 0 (Tooling-Zaehlung); Neusystem intakt — 20 von 20 Kontakten mit Status, 0 Null-Status, MarketingConsentLog__c 0 Zeilen.
- Test-Org vorab verifiziert (Phase 2, Kommentare 24677/24679): Loeschung dort 0AfWU00000dzGiv0AE (10/10), 694/694 Kontakte mit Status, Neusystem intakt.

**Was bewusst nicht darin ist**
- Keine Daten-Migration: Prod hatte 0 Legacy-Datensaetze (Fresh-Start-Regel des Auftraggebers); die Test-Org-Alt-Datensaetze wurden exportiert statt uebertragen.
- Der eigentliche Newsletter-/Event-Versand und jede Marketing-Cloud-Integration — weiterhin nicht Teil dieser Story.

**Deploy-ID**
Prod-Loesch-Deploy 0Afg500000Hr5cTCAR (11/11, 13/13 Tests), Test-Org-Loesch-Deploy 0AfWU00000dzGiv0AE (10/10). Details in den Kommentaren 24685 (Prod) und 24677 (Test-Org).

---

## 16.12.2026 — Marketing-Einwilligung auf Kontakten: Status mit Datum und Quelle, Auto-Ablauf nach 24 Monaten, Widerrufsschutz, Audit-Trail, 30-Tage-Verlaengerungsliste (SCRUM-531, SCRUM-532)

**Was sich aendert**
- Jeder Kontakt traegt jetzt einen Marketing-Einwilligungsstatus: "Keine Einwilligung", "Einwilligung erteilt", "Widerrufen" oder "Abgelaufen". Wird eine Einwilligung erteilt, muessen Datum und Quelle (Web-Formular, Event, Telefon, Schriftlich) erfasst werden — Speichern ohne beides wird abgelehnt, Zukunftsdaten ebenfalls.
- Die Einwilligung laeuft 24 Monate nach dem erfassten Datum automatisch ab: ein taeglicher Job (02:00) stellt sie ohne menschliches Eingreifen auf "Abgelaufen". Eine Erneuerung (neues Datum plus neue Quelle) startet die Uhr neu. Nur aktive Einwilligungen laufen ab — Widerrufene bleiben widerrufen.
- Widerrufsschutz: Eine widerrufene Einwilligung laesst sich nicht casually zurueckdrehen — fuer "Einwilligung erteilt" sind neues Datum und neue Quelle Pflicht.
- Jede Statusaenderung ist nachvollziehbar: wer, wann, von welchem Wert auf welchen — auch die automatische Ablaeufe, die das System selbst vollzieht.
- Das Marketing bekommt die Verlengerungsliste "Marketing_Konsent_Ablauf_30_Tage": alle Kontakte, deren Einwilligung in den naechsten 30 Tagen ablaeuft, gruppiert nach Kontakt-Owner. Der dabei gefundene Bug (SCRUM-532) ist behoben: Kontakte ohne Kontobezug fehlten in dieser Liste still — im Test-Org waren das 517 von 696 Kontakten (74 %); in Prod war der Bug bisher unsichtbar (0 Kontakte ohne AccountId, eigene Zaehlung).
- Bestandskontakte starteten bei Go-Live mit "Keine Einwilligung" — die urspruengliche Go-Live-Regel des Auftraggebers, woertlich angelegt (in Prod 20 von 20 Kontakten, eigene Zaehlung).

**Wo man es sieht**
- Kontakt-Detailseite, oberer Bereich: die vier Einwilligung-Felder (Status, Datum, Quelle, laeuft ab am).
- Report "Marketing_Konsent_Ablauf_30_Tage" im Ordner "Marketing" — die 30-Tage-Liste, gruppiert nach Owner; der Ordner ist fuer den Marketing-Account freigegeben (View).
- Bearbeitungsrechte: Marketing-Nutzer sehen und aendern, Sales-Reps lesen nur (sie erkennen, ob eine Einladung zulaessig ist). Durchgesetzt ueber Permission Sets, gegen eine echte Session geprueft.

**Gemessen in der Prod-Org am 16.12.2026**
- Eigene Prod-Readbacks (PO, nach dem DevOps-Report): 20 von 20 Kontakten mit Status "Keine_Einwilligung" (Go-Live-Backfill vollstaendig); Legacy-Checkbox auf 0 Kontakten; MarketingConsentLog__c 0 Zeilen; 30-Tage-Gate 0. Der Release-Tag release/2026-12-16-SCRUM-531 zeigt per git ls-remote auf 8332918 — der gemergte Squash-Commit ist der getestete.
- DevOps (Kommentare 24654/24655): Core-Deploy 20/20 (0Afg500000Hq8cPCAR), CRT 1/1, UI 7/7; Test-Nachweis 0Afg500000Hq8nhCAB mit 15/15 gegen Prod-Schema. Batch-CronTrigger 08eg500000RVwJkAAL im Status WAITING (taeglich 02:00); Permission-Set-Zuweisungen zurueckgelesen (5 Zeilen: devops-agent Read/Write/System, Meerwais Read/Write) plus Feld-Readback durch eine echte Session; Ordner-Share 0AFg5000002g14zGAA (View fuer Meerwais, POST und GET identisch); Report 00Og5000009XlpNEAS laeuft sauber, 0 Zeilen — die korrekte Tages-1-Baseline. Transparenzhinweis von DevOps: die rohen CRT/UI-Deploy-IDs gingen through Kompression verloren; der Phasenerfolg ist unabhaengig bewiesen.
- Test-Org (Re-Test 24648): 4/4 E2E gruen, Deckung 9/9 PASS — inklusive des zeilenweiten Nachweises, dass ein Kontakt ohne AccountId in einem echten Report-Lauf der 30-Tage-Liste erscheint.

**Was bewusst nicht darin ist**
- Die alten SCRUM-359-Artefakte (Legacy-Checkbox, altes Datumsfeld, zwei alte Validierungsregeln, alte Permission Set) sind noch in den Orgs. Die Abloesung laeuft als eigene Story mit Verbraucher-Zahlung und GDPR-Export als harten Gates; in Prod sind die Alt-Artefakte inert (0 Legacy-Datensaetze), die vier Test-Org-Altdatensaetze bleiben bis dahin unangetastet.
- Der eigentliche Newsletter-/Event-Versand und jede Marketing-Cloud-Integration — nicht angefordert, nicht Teil dieser Story.
- Ein UI-Negativtest war im Test-Org nicht moeglich (2 von 2 Lizenzen belegt); der Apex-runAs-Test ist der Haus-Negativbeleg (24648).

**Deploy-ID**
Prod-Deploy 0Afg500000Hq8cPCAR (Core), Test-Nachweis 0Afg500000Hq8nhCAB (15/15), Tag release/2026-12-16-SCRUM-531 auf 8332918. Details in den DevOps-Kommentaren 24654/24655.

---

## 15.12.2026 — Fix: Account-Freigabe wird nicht mehr vom Scoring verschluckt (SCRUM-530)

**What changes for you**
- Wird ein Account im selben Vorgang angelegt und wieder freigegeben — etwa bei einem Import oder einer Integration — geht die Freigabe nicht mehr still verloren. Der Account-Sperr-Guard (SCRUM-384) gibt jetzt pro Account frei statt einmal pro Transaktion; dadurch beißt sich das am 14.12. ausgelieferte Data-Quality-Scoring (SCRUM-529) nicht mehr mit ihm.
- Fuer den normalen Arbeitsalltag (Pflege, Score, Luecken-Liste, Report) ändert sich nichts sichtbar — der Fix betrifft nur die Kombination aus Anlage und sofortiger Freigabe in einem einzigen Vorgang.

**Where you see it**
- Nirgends direkt — das ist ein Correctness-Fix fuer die Account-Sperre (SCRUM-384) im Zusammenspiel mit dem Datenqualitaets-Score (SCRUM-529).

**Measured in the production org on 15.12.2026 (own read-backs after the deploy)**
- Deploy 0Afg500000Hpe4rCAB: Succeeded, beide Komponenten changed:true, 0 Fehler. Eigener Prod-Readback (Tooling-Abfrage, PO): AccountLockClearHandler und SCRUM384AccountLockTest tragen LastModifiedDate 2026-12-15T15:52:52Z.
- Validierung vor dem Deploy, zwei unabhaengige Belege (DevOps, Kommentar 24624): Drift-Gate-Vollsuite auf Head 4a43b1d (Run 49566738655, success — force-app-Baum per git diff identisch zu master 9778801) und RunRelevantTests-Validierung 0Afg500000HpZrZCAV; in beiden bestand SCRUM384AccountLockTest inklusive test_AC4, fielen nur die zwei dokumentierten Fremd-Tests (SCRUM-441 Known-Red, SCRUM-449 transient).
- Test-Org gemaeß Test-Verdikt (Jira 24621): 384-Suite 11/11 inkl. Regressionstest, der mit altem Code scheitert; 529-Suites 13/13 plus 5/5.
- Release-Tag release/2026-12-15-SCRUM-530 zeigt auf 9778801 (remote gemessen via git ls-remote).

**What is consciously not in it**
- Der behaviorale Endnutzer-Nachweis in Prod (Anlage plus Freigabe in derselben Transaktion ueber eine echte Session) steht aus — keine Endnutzer-Zugangsdaten verfuegbar; der Apex-Regressionstest ist der Beleg.
- Der Test-Org-Speicher (STORAGE_LIMIT_EXCEEDED) blockiert die 384-E2E-Fixture-Seeds; die 384-Logik ist ueber die Apex-Suite abgedeckt. Org-Infrastruktur, wartet auf den User.

**Deploy-ID**
Prod-Deploy 0Afg500000Hpe4rCAB (Validierungen: 0Afg500000HpZrZCAV, Drift-Gate-Run 49566738655), Tag release/2026-12-15-SCRUM-530 auf 9778801. Details in DevOps-Kommentar 24624.

---

## 14.12.2026 — Account Data Quality Score 0 bis 100: Vollstaendigkeits-Bewertung, sichtbare Luecken-Liste, Bereinigungs-Report pro Owner (SCRUM-529)

**What changes for you**
- Jeder Account traegt jetzt einen Datenqualitaets-Score von 0 bis 100. Gezaehlt werden finf Vollstaendigkeits-Elemente: Branche, Website, Telefon, vollstaendige Rechnungsadresse (Strasse, Ort, PLZ, Land) und mindestens ein Kontakt mit E-Mail-Adresse. Je mehr Elemente vorhanden sind, desto hoeher der Score; alle finf ergeben 100.
- Accounts unter 50 werden auf dem Account sichtbar als "UNVOELLLSTAENDIG" gekennzeichnet und zeigen eine kurze Liste genau dessen, was fehlt — der Rep weiss, was er pflegen muss.
- Der Score aktualisiert sich automatisch, sobald sich der Account oder seine Kontakte aendern — auch wenn ein Kontakt hinzugefuegt, geloescht oder seine E-Mail-Adresse verliert. Niemand muss einen Datensatz oeffnen.
- Sales Management sieht in einem Report alle unvollstaendigen Accounts pro Owner, schlechtester zuerst — jede Rep kann gebeten werden, die eigenen Accounts zu bereinigen.
- Nur Sales Operations darf aendern, wie stark jedes Element zaehlt (finf Gewichtswerte auf einem Konfigurationsrecord); alle anderen sehen Score und Luecken-Liste lesend. Ohne Konfigurationsrecord gelten die Defaults (20 Punkte je Element).

**Where you see it**
- Score, Luecken-Liste und "UNVOELLLSTAENDIG"-Kennzeichnung auf dem Account-Layout (Standard-Record-Page); der Report "Kunden_Datenqualitaet" im Ordner "Sales": alle Accounts unter 50, pro Owner, schlechtester Score zuerst.

**Measured in the production org on 14.12.2026 (own read-backs after the deploy)**
- Eigene SOQL-Zaehlung (14.12., PO): 13 Accounts insgesamt, 0 ohne Score (Backfill vollstaendig), 1 unter 50 (Score 0, vollstaendige Luecken-Liste), 3 mit 100 — der Bereich 0 bis 100 ist lebendig.
- Backfill-Batch 707g500001CvOpZ: Completed, 0 Errors. Bestandsaccounts wurden einmalig bewertet, ohne dass jemand sie oeffnete.
- Deploys von master 4c9de82 (PR #258): Phase 1 0Afg500000HnbO1CAJ, Phase 2 0Afg500000HnbRFCAZ (Layouts, Tab, Report), Phase 3 0Afg500000HnegrCAB — alle Succeeded; finale Validierung RunSpecifiedTests: 55 Tests, 0 Fehler.
- Permission Sets: Read-PS und Config-PS dem CLI-User und dem End-User zugewiesen; 4 Zuweisungszeilen zurueckgelesen; alle finf Gewicht-Felder in der Config-PS editierbar.
- Release-Tag release/2026-12-14-SCRUM-529 zeigt auf Merge-Commit 4c9de82 (remote gemessen via git ls-remote).
- Report-Zugaenglichkeit nachtraeglich synchronisiert (14.12., DevOps): der Sales-Report-Ordner in Prod war abweichend vom deklarierten Repo-Stand (accessType Public seit SCRUM-378); ein ReportFolder-Deploy (0Afg500000HnjTdCAJ, Succeeded, changed:true) hat ihn synchronisiert — der Report "Kunden_Datenqualitaet" ist damit fuer alle Nutzer mit Report-Berechtigung, also auch Sales Management, geoeffnet.

**What is consciously not in it**
- Der behaviorale Nachweis durch eine echte Endnutzer-Session in Prod (dass ein Nutzer ohne Sales-Ops-Recht die Gewichtungen nicht aendern kann, und dass der Report in der UI oeffnet) steht aus — keine Endnutzer-Zugangsdaten verfuegbar; der negative Zugriffstest lief in der Test-Org gruen (Tester, alle 8 ACs).
- Die Account-Record-Page aus SCRUM-504 (SCRUM504_LastContact) existiert in Prod, rendert aber per Design kein Layout; falls sie als Default zugewiesen ist, sieht man dort weder Score noch Luecken-Liste. Die Felder liegen auf dem Account-Layout — Nutzer der Standard-Record-Page sehen beide. Ein Nachzug waere eine FlexiPage-Aenderung unter SCRUM-504, nicht diese Story.

**Deploy-ID**
Prod-Deploys (master 4c9de82, Tag release/2026-12-14-SCRUM-529): Phase 1 0Afg500000HnbO1CAJ, Phase 2 0Afg500000HnbRFCAZ, Phase 3 0Afg500000HnegrCAB. Details in DevOps-Kommentar 24611 und docs/SCRUM-529-prod-release-protokoll.md (c376b22).

---

## 10.12.2026 — Group revenue roll-up across account hierarchies: own figures, subtree totals, key-account marking (SCRUM-521)

**What changes for you**
- Every account now carries two sets of figures: its own — won revenue of the last twelve months and open pipeline — and the figures of its own subtree, the account plus everything below it in the hierarchy however many levels deep, plus the number of accounts below it. The topmost account of a group shows the total for the entire group.
- A group whose total won revenue of the last twelve months exceeds the threshold is marked as a key account group, and every account of the group carries the marking, so the sales team sees it on any branch. The threshold is one value on the Key Account Threshold record; Sales Ops maintains it without IT.
- The figures stay correct through change on their own: a subsidiary moving under another parent updates both groups, merges and won/lost/deleted deals recalculate asynchronously, and a nightly run lets deals leave the twelve-month window — markings can disappear.
- An account can never become its own parent, directly or through several levels; users who try get a clear message.
- Sales reps see the group figures on the account; only Sales Management and Sales Operations see how close a group is to the threshold (percent-of-threshold figure).

**Where you see it**
- The new fields on the account layout, and the report "Schluesselkunden_Gruppen" in the folder "Sales": all key account groups with their totals, largest first, one row per group.

**Measured in the production org on 10.12.2026 (own read-backs after the deploy)**
- Deploys from master 0d914b2 (PR #252, head b4f5aad): Phase 1 fields/object/layout (deploy IPCAZ, validate FBCAZ); Phase 2 report type + report (K1CAJ / LdCAJ); Phase 3 Apex, triggers, permission sets (deploy HfrHtCAJ, validate r1lCAB with 31/31 PASS).
- Tooling and describe read-backs: 11 Apex classes live (10 Group* plus SCRUM521_GroupFiguresFlsTest); all 8 account fields present and visible through the CLI session (own describe); the Key Account Threshold object with its threshold field present.
- Exactly one nightly registration: "SCRUM-521 Group Rollup Nightly", cron 0 0 3 * * ? (03:00 in the Prod org timezone), state WAITING, first fire 11.12. 11:00 UTC.
- Permission sets: all three assigned in Prod — 6 assignment rows read back by DevOps, field read-back through an entitled session OK. Test-Org assignments do not propagate (SCRUM-428).
- Prod holds no account parent-child relationships yet (0 accounts with a parent, counted 10.12.), so no group totals can show yet; expected markings and observed markings are both 0 today, consistently. Existing deals populate at the first nightly run; new deal events recalculate immediately.
- Release tag release/2026-12-10-SCRUM-521.

**What is consciously not in it**
- Report-level sharing (opening the report for sales management) could not be set via CLI — both analytics endpoints return 403, verified twice — a one-minute manual opening in the Prod UI is pending as a user check.
- Multi-currency conversion is not in it: multi-currency is disabled in the orgs (verified two independent routes), figures sum the opportunity amount without conversion.

**Deploy-ID**
Prod deploys (master 0d914b2, tag release/2026-12-10-SCRUM-521): Phase 1 IPCAZ (validate FBCAZ), Phase 2 K1CAJ + LdCAJ, Phase 3 HfrHtCAJ (validate r1lCAB, 31/31 PASS). Full deploy IDs and the mid-release finding (four external house tests failing RunRelevantTests while the drift gate was green nine minutes earlier) in DevOps comment 24551.

---

## 08.12.2026 — Discounts now need approval before a deal is closed Won (SCRUM-509)

**What changes for you**
- A discount on an opportunity no longer rides straight through to a closed-Won deal. Under the new policy, the request follows the band it falls into — measured from the policy records now live in Prod: up to **5 %** of the deal amount needs no approval, up to **15 %** the responsible manager decides, and above the band limits the **Head of Sales** approves; for deals above **50 000** the Head-of-Sales step is mandatory (the flag is set on the upper band record). The thresholds live in one config record and two policy bands — Sales Ops changes them without IT and without a deploy.
- The **Discount Request record page** is active in Prod again: the object's View override points to the FlexiPage *Discount_Request_RecordPage* (read back from the org after the deploy).
- Two schedulers were set up in Prod on 08.12. (08:04 UTC, both state WAITING): the **monthly commission run** (SCRUM-507, `0 0 4 1 * ?`) and the **daily discount escalation** (SCRUM-509, `0 0 6 * * ?`). Class-level mapping was not queryable via SOQL (`CronTrigger` exposes no job-name field); the names come from the release owner, the creation timestamps corroborate them.

**Measured in the production org on 08.12.2026 after the deploy**
- Deploy `0Afg500000HZpdlCAD`: **Succeeded, 17/17 components, 0 errors**. Pre-deploy validation `0Afg500000HZpU5CAL` (RunRelevantTests): 0 component failures, no Apex test relevant to this object/list-view package.
- Org read-back (retrieve): the stored `Discount_Request__c` carries the View override `<content>Discount_Request_RecordPage</content><type>Flexipage</type>`; the FlexiPage itself exists in Prod (`0M0g50000076DxpCAE`).
- Config record `a0Mg50000014iY9EAI` (Level-2 approver = Head of Sales `005g5000009C38DAAS`, reminder 2 working days, escalation grace 2 working days, re-approval threshold on amount change 10 %) and both bands (`a0Pg5000001EYkPEAW` 0–50 000, `a0Pg5000001EYkQEAW` above 50 000.01 — each 5 % / 15 %, Head-of-Sales flag only on the upper band) were inserted in **one DML** and read back by SOQL: values exact, the guard triggers ran clean.
- Feature surface confirmed live in Prod by tooling query: **8 Apex classes** (approval controller/service/handler/notification, escalation batch+scheduler, both test classes) and **5 triggers** (approval trigger plus the config/entry/band/delegation guards); the retrieved `discountApprovalPanel` bundle carries the SCRUM-512 template fix (**7 `data.*` bindings**).
- **20 PermissionSetAssignment rows**: all ten discount permission sets (`SCRUM509_DiscountApproval_{Write,Rep,Approver,Finance,SalesOps}` and `SCRUM445_Discount_{Manager,Notice,Owner,Read,System}`) assigned to both business users.

**Where you see it**
- The Discount Request record page (reactivated), the discount approval panel on the opportunity, and the single config record plus the two bands for threshold tuning.

**What is consciously not in it**
- The **SCRUM-513 fix** (test-only: removes a flaky fixture precondition in `SCRUM507CommissionEngineTest`) is **not** in Prod yet — PR #241 awaits Architect approval, and nothing merges without it. Prod holds the flaky version until the second, small deploy lands; until then the Prod-Org Drift Gate can go red intermittently on that one test.
- The two test classes are deployed (org == repository) but were **never run in Prod** — they create user fixtures, and a Prod run would keep them permanently. Their green verdicts come from Test-Org (E2E 3/3, AC7/AC10 sign-off in comment 24438) and from CI.
- Whether the 445 validation rule `No_Won_Without_Approval` is active in Prod could not be read from the org (every retrieve form returns a placeholder — documented in `docs/SCRUM-509-notizen-devops.md`); the repository state says inactive.

**Deploy-ID**
Prod deploy `0Afg500000HZpdlCAD` — **Succeeded, 17/17 components, 0 errors** (Prod-Org `00Dg500000DkTtzEAF`). Pre-deploy validation `0Afg500000HZpU5CAL` (RunRelevantTests, 0 component failures). Feature merge `ff345fe` on master (PR #239, head `7856f81`, CI run 47877539146 — green on attempt 2 after one rerun, 5/5 checks including the Prod-Org Drift Gate; landing byte-identical to the CI head). Record-page re-activation `58a67e1` (PR #243, CI run 47934074086, 5/5 green). Release manifest `manifest/scr509-phase3-prod.xml`. Release tag `release/2026-12-08-SCRUM-509`.

---

## 06.12.2026 — Commission statements are calculated automatically, monthly per rep (SCRUM-507, placement SCRUM-508)

**What changes for you**
- Finance no longer rebuilds the commission spreadsheet by hand: each month a statement is calculated per rep from that rep's won deals — base rate up to the quarterly target, higher rate above it. Splits on shared deals follow maintained percentages that sum to 100; a cancellation or reduction within 90 days of close is clawed back in the month of the event, never by editing a past month.
- The rep's manager reviews and approves the statement; approved statements are locked and later corrections appear in the following month. Sales Ops maintains targets and rates per rep, quarter and product family — no IT.
- Placement (SCRUM-508): the commission tabs and the statement record page are live, so reps, managers and finance can reach the statements.

**Where you see it**
- The commission tabs and the commission statement record page in Prod. The monthly figures themselves arrive with the first scheduled run: cron `0 0 4 1 * ?` (established 08.12. 08:04 UTC, state WAITING) fires on the 1st of the month in the Prod org timezone (America/Los_Angeles), about 12:00–14:00 German time — first automatic generation on 01.01.

**Deploy evidence (DevOps release record, comment 24365, tag commit 16ede85)**
- Phase 1 `0Afg500000HWUHJCA5` Succeeded 82/82 (6 objects, 42 fields, 19 classes, 7 triggers, 5 permission sets, 2 LWCs, list view); Phase 2 placement `0Afg500000HWUnZCAX` 8/8 (2 tabs, record page FlexiPage `0M0g50000075JpBCAU`, tab settings on 5 sets); Phase 3 object override `0Afg500000HWWarCAH` 9/9; 10/10 permission set assignments read back. Tags `release/2026-12-06-SCRUM-507` and `release/2026-12-06-SCRUM-508` on `16ede85` (remote-verified, ancestor of current master).

**Consciously not in it (as of 06.12.)**
- The scheduler was not yet established at release time (it followed on 08.12.). Prod held won deals but no commission configuration — quarterly targets and rates per rep — so no statement could be calculated yet; once the configuration exists, the first statement can be generated (the 01.01 cron fires regardless) and checked against the AC2 figures. That configuration is the open ops step.
- The test classes were not run in Prod (house rule); their green verdicts come from Test-Org (49/49) and CI.

---

## 05.12.2026 — High-value deals now say whether a decision maker is on the deal, and block the late stage without one (SCRUM-506)

**What changes for you**
- Every open opportunity now carries three read-only fields: **Hat Decision Maker** (yes/no), **Decision Maker(s)** (the names, sorted) and **Decision Maker fehlt** (this deal is open, above the configured amount, and has no decision maker recorded). They follow the contact links automatically — linking a contact with the role *Decision Maker* fills them, unlinking empties them.
- A deal **at or above the configured amount** can no longer be moved into a late stage (from the configured start stage onwards) while no decision maker is recorded. The save is refused with a German message that names the reason and how to fix it; the stage stays where it was. Below the amount, or before the start stage, nothing is blocked.
- Removing the decision maker again does **not** push the stage back — the deal is simply marked *Decision Maker fehlt*.
- **Sales Ops changes the rules without IT and without a deploy:** one record on the new object *Decision-Maker-Regel* holds the amount threshold and the start stage. Editing it immediately re-evaluates every open deal.
- A manager gets the list **Chancen Ohne Decision Maker** (Sales folder): their own team's open deals above the amount without a decision maker, largest amount first, Won/Lost excluded, and only the deals the viewer is allowed to see.

**Measured in the production org on 05.12.2026 after the deploy**
- 31 opportunities, **13 open**. **4** are marked *Decision Maker fehlt*: United Oil Plant Standby Generators (675 000, Needs Analysis), United Oil Refinery Generators (270 000, Proposal/Price Quote), United Oil Installations (270 000, Negotiation/Review), Grand Hotels Guest Portable Generators (250 000, Value Proposition).
- **0** decision-maker contacts exist in Prod yet, so **0** deals show *Hat Decision Maker* — that is the correct result, not a failure: an independent recount over all 31 opportunities agrees with the stored flags on every single one (**0 mismatches**), and **0** closed deals carry a flag.
- The rule record exists exactly once (threshold 250 000, start stage Negotiation/Review). The one-shot backfill finished **Completed, 1/1 items, 0 errors**. All three permission sets are assigned to both business users (**6 of 6** assignments read back), and all three new fields read back through a real session with field-level security enforced.

**Where you see it**
- The opportunity record (three new read-only fields), the report *Chancen Ohne Decision Maker* in the Sales folder, and the single *Decision-Maker-Regel* record for the threshold and start stage.

**What is consciously not in it**
- The two test classes are deployed (so the org and the repository hold the same code) but were **never run in Prod** — they create user fixtures, and a Prod run would keep those users permanently. Their green verdict comes from Test-Org (16/16) and from the CI Prod-Org Drift Gate, which validates the whole source against Prod with all local tests.
- **No nightly job.** The backfill is a deliberate one-shot; the flags are maintained by triggers afterwards.
- **No Lightning record-page placement.** The fields are covered by the Classic layout from the repository; putting them on the Lightning record page is an App Builder step and a product decision, not a deploy.
- The pre-deploy validation was **red on six test methods, none of them from this ticket** — two are on the reviewed known-red list (`ci/prod-known-test-failures.txt`, SCRUM-500) and four fail on fields that this same session confirmed **do exist** in Prod (`Account.Contacts_Without_Mark__c`, `Opportunity.Followup_Required__c`), which is the documented "field not yet visible to the test user" pattern. The validation reported **zero component failures**, i.e. all 20 components resolved. Recorded here rather than waived silently.

**Deploy-ID**
Prod deploy `0Afg500000HVLUbCAP` — **Succeeded, 20/20 components, 0 errors** (Prod-Org `00Dg500000DkTtzEAF`). Pre-deploy validation `0Afg500000HVKrtCAH` (RunRelevantTests, 0 component failures). Merge `8321faa` on master (PR #235, head `db1f3ad`, CI run 47549637158 — 5/5 checks green including the Prod-Org Drift Gate; the merged tree is byte-identical to that head). Release manifest `manifest/scr506-prod-release.xml`. Release tag `release/2026-12-05-SCRUM-506`.

---

## 05.12.2026 — The duplicate warning now follows each rule, not the org (SCRUM-502)

**What changes for you**
- A new customer whose **website** matches an existing one now gets the same warning as the name-similar duplicates — previously only the name rule warned in Prod. Measured in the production org on 05.12.2026 after the deploy: a candidate carrying `http://www.uos.com` produced exactly **3** warning rows (the United Oil & Gas Corp. / UK / Singapore trio), each naming the existing record and carrying a link to it; a candidate with a unique name and website produced **0** rows.
- This closes the gap the 03.12.2026 entry (SCRUM-497) left open: „a customer that is only recognisable by an identical website gets no warning at all“.
- The warning never blocks the save — the record is saved and confirmed afterwards (see the SCRUM-503 entry below).

**Where you see it**
- The checked new-customer screen and the duplicate list, same as SCRUM-497. One warning text per pair, in Test-Org and Prod alike.

**What is consciously not in it**
- The read-back was exercised against the **deployed controller and the bundle retrieved from the org** (the same entry points the form calls) — no live browser click-through was run by DevOps; UI test execution belongs to the Tester.
- The standard „new customer“ button still shows no warning — unchanged, by design.

**Deploy-ID**
Prod deploy `0Afg500000HUsduCAD` (3 components, 0 errors); check-only validate job `0Afg500000HUsZ3CAL`, **20 of 20** tests green. Merge `32e4e44` on master (PR #232, head `ba6391b`, CI run 47386737708 5/5 green, Architect approval pinned to that head). Release tag `release/2026-12-05-SCRUM-502`.

---

## 05.12.2026 — The new-customer screen now confirms a save that actually saved (SCRUM-503)

**What changes for you**
- Before this fix, the create path printed „The customer could not be saved.“ on **every** save — including the ones that landed, so a colleague either lost a customer silently or created a second one by retrying. The screen now reads the confirmation the controller actually returns and prints „**Saved: <name>**“ when the record is in the org.
- Measured in the production org on 05.12.2026 after the deploy: a save returned `saved=true` with the new record's name and Id; the record was confirmed present (count 1), then deleted again by the read-back itself (0 leftovers). The bundle retrieved **from the org** carries the fixed reader (`res.saved === true`, the „Saved: “ wording, zero reads of the old wrong keys).

**Where you see it**
- The new-customer screen, after saving — the confirmation names the stored record.

**What is consciously not in it**
- Same scope note as above: controller-contract and org-retrieved-bundle read-back, not a live browser session.
- The full E2E guard spec for this fix (`SCRUM-503-save-confirmation.spec.ts`) lives on the Tester's branch `tester/SCRUM-503-save-confirmation`, not on master — the fix itself is verified by the org read-back.

**Deploy-ID**
Same Prod deploy `0Afg500000HUsduCAD` as the SCRUM-502 entry above; validate job `0Afg500000HUsZ3CAL` (20/20 tests green).

---

## 03.12.2026 — A new customer is now shown next to the customers that look like the same company (SCRUM-497)

**What changes for you**
- When you save a new or changed customer whose name is very similar to an existing one **in the same city**, the screen asks once: „Use one of these records?" and shows the existing records. Measured in the production org on 03.12.2026: for the pair Mueller / Mueller in one city exactly **one** warning appeared, with that text.
- There is now one list of customers that probably belong together, for you to clean up by hand. In the production org it shows **3** pairs today: the three United Oil & Gas records (New York, UK without a city, Singapore) that share the website http://www.uos.com. The list prints its own limits (**2000** rows, **50** per group), so a cut-off family cannot be mistaken for a complete one.
- Nothing is merged, renamed or deleted because of this check, and no field of a customer was touched.

**Where you see it**
- The warning appears on the screens that were released with this ticket: the checked new-customer screen and the duplicate list. The plain standard „new customer" button still shows no warning.
- On a customer record **2** buttons and **2** links to these pages were released; they exist in the production org (read back: two links on the customer object, linkType url, and both buttons in the customer layout).

**What is consciously not in it**
- **A customer that is only recognisable by an identical website gets no warning at all** in the production org. Measured: inserting a fourth customer carrying www.uos.com produced no warning from any side, and the record was saved. So the list knows these three, the warning does not. Carried by **SCRUM-502** („warn per rule, not per org"), which the user opened on 03.12.2026.
- The one warning that fires is the platform's own, and in the measured insert the record was **not** saved. This release does not promise what you do after that question; the promise that nobody gets blocked is still open on that path.
- **Nobody has ever opened these two pages in a real session.** The buttons and links exist, no session proved they land on the pages. If a colleague cannot open them, that is a new ticket for the user to decide, not something to patch around.
- The negative test (a colleague with fewer rights must not see a wider list) was never run: the test org has no such colleague (9 Users, **0** assignments). That row stays untested.
- One defect of the check itself is not fixed here: when a colleague clears a typed field, the list of the previous input is still shown — **SCRUM-501**.

**Deploy-ID**
Prod deploy `0Afg500000HQVZRCA5` at 2026-12-03T13:33:41Z (20 components, 0 errors); check-only validate job `0Afg500000HQUVJCA5`, **34 of 34** tests green. Release tag `release/2026-12-03-SCRUM-497`. Merge c0819d2 on master, CI green at head 2c92d2e.

**Live-Beleg (PO read-back in Prod-Org, 03.12.2026)**
- `sf data query -o Prod-Org --use-tooling-api` on ApexClass Name = 'AccountDuplicateController' → **1** record; CustomerDuplicateService, CustomerDuplicateReport, CustomerDuplicateRow and the 8 SCRUM497 test classes all present. FlexiPage → **2** AppPages live (New_Customer_checked, Customer_Duplicate_Overview). WebLink WHERE EntityDefinitionId = 'Account' → **3** records: the two story links plus one older link.
- Account census **13**, BillingCity not null **11**, Website not null **12**; the three uos.com rows above are in the org, so the list has content — an empty list would have been the trap, it is not. Fixture census TEST-497 → **0**.
- Read back by DevOps, not by me: the guard trigger's Active state (SOQL has no Trigger entity, my query answered unexpected token), the layout's two buttons (Layout is no sObject), and the controller's own output of 3 business pairs / 0 fixture rows.

## 01.12.2026 — Die production org now runs the same test code the repository does (SCRUM-496)

**What changes for you**
- Nothing you click, fill or read in a record changes. What changes is the next release check: the production org no longer answers the release validation with test classes that are not in the org. **13** test classes were brought over - **11** that existed only in the repository (the FLS and value tests of SCRUM-344, 378, 396, 398, 405 and 441) and **2** that were an older copy in the org than on the trunk (`SCRUM445DiscountApprovalTest`, `SCRUM449OpportunityRiskFlsTest`). The deployable tree holds **193** classes, the org answers **197** records, and the difference is exactly **4** platform templates (`DeveloperEditionUtils(Test)`, `PostInstallScript(Test)`) that exist in the org and belong to no ticket - so nothing the repository has is missing from the production org any more.
- All four test errors that nobody could explain are now answered. The four classes ran in the production org, green, before and after this release: `SCRUM442AccountRollupTest` **6 pass / 0 fail** (4,978 ms) and `SCRUM367OpenCasesRebuildScaleTest` **2 / 0** (28,437 ms) at 10:42:50, re-executed after the release at **2 / 0** (27,981 ms) and **6 / 0** (5,438 ms), and `SalesDepartureHandoverTest` **7 / 0** - every row `Pass`, so there is no failing assertion text left to quote. Their cause: the org ran the **older shape** of those classes - unscoped `COUNT()` reads and a batch size tuned to org size, which answers very differently at **13 Accounts / 20 Contacts / 3 open Cases** in the production org than at 324 / 696 / 621 in the test org. The rows themselves came from a validation job that was **cancelled at 546 of 619 tests** - an unfinished run is not a verdict.

**Where you see it**
The next pull request's "Prod-Org Drift Gate" checks the change against the production org and runs its tests; before this release it stopped because the org lacked the code. The org now holds the same classes the repository has - **197** Apex classes read back today, all 13 named ones among them. The release tag is `release/2026-12-01-SCRUM-496`.

**What is consciously not in it**
- **The 13 released classes were deployed, not run.** The deploy answered `Running Tests - Skipped`, so no test budget was spent and none of these 13 executed in the production org. The runs above are on classes outside the 13 - they closed the four unexplained errors, they are not a run of the released set. Whatever these 13 expose in the next Drift Gate gets its own ticket, never an allowance.
- **No production behaviour changed**: no trigger, no field, no permission moved. The deploy operations were exactly 11 Created + 2 Changed classes (22 including the meta files), and on the trunk the only files that arrived are the seven SCRUM-495 artefacts.
- **The allowlist stayed empty.** `ci/prod-known-test-failures.txt` on the trunk holds **0** allowances (740 bytes of comment lines, measured today), so a test that fails now fails in every pull request; loosening that file is a separate decision.

**Deploy-ID**
Prod deploy `0Afg500000HKrBHCA1` (`Succeeded`, from a fresh worktree at master `abde01c8732c…`); Release-Tag `release/2026-12-01-SCRUM-496`.

**Live-Beleg (PO read-back in Prod-Org, 01.12.2026)**
- `git ls-tree -r origin/master --name-only force-app/main/default/classes | grep -c '.cls$'` -> **193**; `sf data query -o Prod-Org --use-tooling-api -q "SELECT Name FROM ApexClass"` -> **197** records, all 13 names among them; the 4 org-only records are the platform templates above. `SCRUM463ProbeTest` sits in `tests/fixtures/scr463-validate/…`, outside the deployable tree, so the gate's `--source-dir force-app` never sees it and its missing org record is correct.
- Retrieved into a throwaway worktree and md5-compared against the trunk blobs modulo the final newline: `SCRUM367OpenCasesRebuildScaleTest` 11,011 B vs 11,012 B, `SCRUM442AccountRollupTest` 15,039 B vs 15,040 B, `AccountSatisfactionRebuilder` 8,938 B vs 8,939 B (the org copy carries **7 x `@testVisible`**, so the seam is live there), `SCRUM445DiscountApprovalTest` 30,004 B vs 30,005 B with **11** mentions of `SCRUM459_FollowupMonitoring` in both - all **equal**. The staleness is closed in the org, not merely explained.
- Residue after the release: `Alias LIKE 's495%'` **0**, `User` **9**, `Account` / `Opportunity` / `Contact` / `Case` (locator `Subject`) with `LIKE 'TEST%'` all **0**, `Lead` **22**. The `PermissionSetAssignment` total is **not** my read-back - `AssignedUser` answers `INVALID_FIELD` on that entity - so the 211 figure stays DevOps'.

---

## 30.11.2026 — A new lead now records why it came to its owner, and the region rule is wired up (SCRUM-487)

**What changes for you**
- The Lead record carries five new entries that say how it came to its current owner: the **reason** it was given to that person - by region, because the postal code matched no region, because the region had nobody available, by hand, or because the switch is not filled yet; the region that was used; whether the choice was automatic; who owned it before; and when it was changed. You can read later how a lead got to its owner, and a lead that was assigned by hand is never taken away automatically.
- The choice itself is made on every incoming lead, whichever route it arrives on - a colleague typing it in, or a list of several thousand imported at once. (The org has **no web form today**: all **7** Leads marked "Web" were stamped `2026-06-25T17:12:01Z` by one setup user, which is a sample delivery, not a route. The trigger would cover such a route the moment one exists - but the two routes you can use today are typing and importing.) Regions are resolved from the company's postal code, the roster shares the leads fairly in turn within a region, and a postal code that belongs to no region - or none at all - goes to one fallback person sales management chooses.
- **A lead created while the switch is not filled is no longer silent - as far as the creating account can write the new fields.** It keeps its creator as owner and records "the switch is not filled" as the reason, so sales management sees the missing configuration on the lead itself instead of a green that behaves dead. The set that writes them grants all five Lead fields as editable; the set that only reads them grants none. If a creator's profile does not allow the write, the handler catches it, the import stays green, and that lead really is silent - which account can do what is stated below as not yet verifiable.

**Where you see it**
Open any Lead: the five new entries sit in its details. Nothing has to be switched on and no page changed shape. The accounts that may read them were verified to be granted in the production org (see the counts below).

**What is consciously not in it**
- **The roster is not filled, so no lead is handed to a salesperson yet.** The regional table holds **0** rows, the fallback person is not set, and the approval-manager table holds **0** rows (measured today in the production org: `SalesRegionAssignment__c` 0, `SalesLeadFallback__c` 0, `DiscountApprovalManager__c` 0). What you get today is the visible "switch not filled" marker, not a region choice. Filling both entries is sales management's task ([SCRUM-486](https://meerwaisosmani.atlassian.net/browse/SCRUM-486)); until they hold rows, the promise "a new lead gets a salesperson of the region" does not hold in production - and **0** Leads have been created since the deploy anyway, so not one record exists yet that shows any of it.
- **A colleague on holiday is not skipped, and nobody is skipped for being full.** The shipped config class says so on its own header ("CUT 2026-11-29: the absence skip, the capacity limit and the two-working-day takeover rule ... live with the follow-up story"). There is no capacity figure on a user in the production org either.
- **The two-working-day takeover is not in this release.** A lead whose owner has not recorded a first contact attempt is **not** moved to the next colleague: the shipped code carries no takeover rule and no counter (`LeadOwnerTakeoverBatch`, `LeadOwnerTakeoverScheduler` and `Takeover_Count__c` exist nowhere on the trunk). That promise is [SCRUM-491](https://meerwaisosmani.atlassian.net/browse/SCRUM-491)'s story, not this one.
- **Four of the nine reason values are placeholders for that follow-up story**: `Skipped_Absent`, `Skipped_Voll`, `Two_Day_Rule`, `Takeover_Limit` exist in the picklist and nothing writes them. The five this release writes are `Region`, `Ohne_Postalcode`, `Region_Ohne_Eligible`, `Hand`, `Config_Zugang`.
- **No test ran in the production org.** The **three** test classes of this release were deployed to close drift only; their fixtures are not self-cleaning (24 inserts, 0 deletes, and the bulk class expands to 2000 leads), so they were never run there and must not be run there before they track and delete their own records. The counts below describe the clean org, they are not a run result.

**Deploy-ID**
Prod deploy, five jobs: phase 3a `0Afg500000HItfNCAT`, 3b `0Afg500000HItgzCAD`, trigger 3d `0Afg500000HItdmCAD`, `Trace_System` `0Afg500000HIsucCAD`, test classes `0Afg500000HIrFOCA1`. Release reached master `c4f812dc94c0de816b0a97e81040c7950a16c89a`; Release-Tag `release/2026-11-30-SCRUM-487`.

**Live-Beleg (PO read-back in Prod-Org, 30.11.2026)**
- `sf sobject describe -s Lead` answers **71** fields, and all five trace fields are among them (`Owner_Distribution__c`, `Owner_Region__c`, `Owner_Distributed__c`, `Owner_Change_On__c`, `Owner_Prev__c`). Before the release the same call answered 66 with none of them. The release comment's figure of 79 counted `"name"` tokens over the whole describe document, not the `fields` array - the org answers 71 today and the entry carries that.
- Permission Sets, checked rather than assumed: `PermissionSet WHERE Name LIKE 'SCRUM487%'` → **4** sets; cross-matching the org's 211 `PermissionSetAssignment` rows → **8** rows, each set assigned to exactly **2** users (`005g5000009C38DAAS`, `005g5000009C4M4AAK`).
- Counts measured with my own queries: `SalesRegionAssignment__c` 0 · `SalesLeadFallback__c` 0 · `DiscountApprovalManager__c` 0 · `SELECT Id FROM Lead` 22 · `Lead WHERE Owner_Distributed__c = true` 0 · `Lead WHERE CreatedDate >= 2026-11-30T00:00:00Z` 0.
- Read on the shipped components, not assumed: master's `LeadOwnerDistributionConfig.cls` names the cut in its header (region distribution only), its five reason constants sit at L31-38, and `Lead.Owner_Distribution__c.field-meta.xml` carries nine picklist values of which the four above are reserved. `manifest/scr487-phase5-tests.xml` names three members, matching the three classes on the trunk.
- Not verifiable from here: whether the five fields read for an account that holds `SCRUM487_Lead_Trace_Read` but not for one that does not - that needs a real session, and I do not log anyone in. What is verified is that the assignments exist in the production org.

## 30.11.2026 — A Rückruf wish noted when an Opportunity is created already has its Task (SCRUM-441)

**Was sich aendert**
- Sets the **Rueckruf gewünscht** checkbox at the moment an Opportunity is created — a colleague types it in, it arrives from the website, or it is part of an imported list — the **Rückruf Task exists right away**. Before, nothing existed until the record was saved a second time; the wish was invisible until someone touched the record again.
- The Task looks the same as before: Subject „Rückruf: " plus the name of the Opportunity, due date = the Rückruf date, priority **Hoch**, owner = the owner of the Opportunity. One Task per Opportunity, never a second one — a record that already carries a Task in the same import gets no duplicate.
- An import of 2000 records brings 2000 Tasks in one pass, one query per chunk of the import — not one query per record. Nothing has to be re-saved after an import.
- Nothing that worked before changed: a date change still moves the **existing** Task, unchecking still parks it as **Deferred**, and a Task that was set by hand stays as it is.

**Wo man es sieht**
Nothing new to open and nothing to switch on. Open the Opportunity: its Task sits in the Task overview of the Opportunity's owner, linked to the record, and the Teamleitung sees the open Rückrufe there. The difference is timing: right after the record is created, the Task is already there.

**Was bewusst nicht drin ist**
- **Existing records keep what they have.** The Task is created when a record comes in; Opportunities that are already in the org are not touched, and no old record gained a Task.
- In production the behaviour has not yet run on a business record. Measured today in the production org: **0** of 31 Opportunities carry the checkbox, and **0** Rueckruf Tasks exist. The one proof run was on a record that was created for it and deleted afterwards. So the wiring is live, and you see it the first time a colleague sets the wish while creating an Opportunity — until then the page looks exactly as it did before.
- No e-mail to anyone, no report, no dashboard, no new field on the page — and no change to any other detail of the Opportunity.

**Deploy-ID**
Prod deploy `0Afg500000HHq0SCAT` (30.11.2026 12:14:58Z, 2 components, 2 deployed, 0 errors — handler plus trigger); pre-deploy check-only validate `0Afg500000HHzEzCAL`; master `e8645ada` via PR #218 (squash, head `c35988c`); Release-Tag `release/2026-11-30-SCRUM-441`. Gate verdict: CI run 46409047418 at the merged head, 5 of 5 jobs.

**Live-Beleg (PO-Read-back in Prod, 30.11.2026)**
- Retrieved `ApexTrigger:OpportunityOverdueReset` from the production org: line 24 reads `RueckrufTaskHandler.handleAfterInsert(Trigger.new);` inside the after-insert branch; `handleAfterInsert` appears once in the trigger and once in the handler (`RueckrufTaskHandler`).
- Counts measured with the same queries: `Opportunity WHERE Rueckruf_desired__c=true` → 0 rows; `SELECT Id, Name FROM Opportunity` → 31 rows; `Task WHERE Subject LIKE 'Rückruf%'` → 0 rows. The behaviour is live; no business record exercises it yet, so it is stated as untested on real data, not as a pass.
- Not verifiable: the field count of the Opportunity detail page. `Layout:Opportunity-Standard` is not present in this org and both layout endpoints answer NOT_FOUND; the deploy carried two Apex components and no layout, so nothing on the page could have been dropped by it.

## 29.11.2026 — An account manager on holiday or off sick: the absence is recorded and their deputy works the customers (SCRUM-457)

**What changes for you**

- An absence is now a record of its own: who is away, who covers them, from which date, until which date. Nothing about the customer changes — the customer keeps its owner.
- On the customer page one line was added, a section **Fehlzeit** with one value, read-only. Outside an absence it is empty, so the page looks exactly as it did before.
- The values that drive it (absence start, end, deputy, "in window", "no deputy", plus the deputy's own window) exist on the customer record too, but deliberately not on the page — they are read by the overview, not typed.
- The team lead gets one overview: **Fehlzeiten nach Kunde** — every customer whose manager is absent now or within the next 14 days, with manager, absence period, deputy, and a mark for rows that have no deputy.

**Where you see it**

- Customer record page: the section "Fehlzeit" with the one display value.
- Overview report "Fehlzeiten nach Kunde" (a customer list with those columns).
- Nothing else moves: the owner of a customer is never changed by this feature.

**What is deliberately not in there**

- **There is no absence data in the production org yet** — 0 absence records exist today, so 0 customers show a line in the "Fehlzeit" section. The feature is live, the data starts with the first absence someone records.
- **A future absence is not on the customer page.** It belongs to the team-lead overview; the page only shows an absence that is running.
- One test of this delivery fails in the production org for a reason this release does not touch: `SCRUM457AbsenceSyncTest.teamLeadRecordsAbsenceForAColleague` (mixed DML order inside the test class). It has its own ticket; it is a defect of the test, not of the feature.
- The delivery is **not in the repository's main branch**: it lives on the release branch and in the production org. It reaches the main branch with the SCRUM-488 merge, and that merge must carry the production org's layout, not the older one from 31.10. — the older one would drop the two customer-page sections that other deliveries added.

**Evidence**

- Released to the production org on 29.11.2026 by DevOps: deploy operations `0Afg500000HGVeoAOB` (22 components, 22 deployed, 0 errors) and `0Afg500000HGWYPCA5` (re-deploy of the same manifest, 21 components, 0 errors), plus one corrective layout redeploy `0Afg500000HGXz7CAH` (1 component). Pre-deploy metadata validation ran check-only over 19 components with 0 errors.
- Carried by the release tag `release/2026-11-29-SCRUM-457`.
- Read back in the production org after the deploy: `AbsenceSyncTrigger` active on `Absence__c`, the eight customer fields present, the three permission sets assigned to two users each (6 `PermissionSetAssignment` rows), and one real customer read through a session holding the sets — `SELECT Name, Absence_Anzeige__c, Absence_Start__c, Absence_Ohne_Deputy__c FROM Account` returned rows, no "No such column".
- The production customer page keeps its other sections: the deployed layout carries 51 fields, the live pre-deploy layout had 50, and the only new one is `Absence_Anzeige__c` — `Company_Size__c` and `Is_Key_Account__c` (from earlier deliveries) are still on the page.


## 29.11.2026 — A salesperson who leaves hands their customers and open deals over to their manager (SCRUM-483)

**What changes for you**

- When IT switches off a person who works in sales, that person's customers and their
  not-yet-finished deals are reassigned to the person's manager. Deals that are already
  Closed Won or Closed Lost keep the person who worked on them — they belong to that
  person's results.
- A salesperson without a manager gets the one fallback person for the whole sales team
  instead. Sales management chooses and changes that person on a page of their own; IT
  is not involved and does not get asked. In production this fallback is now entered:
  FALLBACK-0000 "Fallback_Sales_Management" points at `Meerwais Osmani`.
- Who counts as one of the sales people, and who their manager is, lives in one table
  you fill yourself (the same table that drives the discount approvals). On the release
  day that table holds no sales people in production — so a departure moves nothing
  until the sales people and their managers are entered there. That table, not the
  switch-off, decides what the sweep recognises.
- Every takeover is recorded twice: on the moved customer and deal (by whom, on when,
  which takeover run), and in one takeover row that says how many customers moved, how
  many deals moved, how many stayed where they were, and — when nothing moved — why.
- A whole team switched off at once is handled in one sweep. A takeover that goes wrong
  never blocks the switch-off: the person stays deactivated and the reason is shown in
  that row, not hidden in a log.
- Only the system does this; a sales person cannot call the takeover. Nothing else
  happens: no emails, no changes to amounts, stages or dates; contacts, cases and
  everything else stay as they are.

**Where you see it**

- One overview for the person who received records: the report "Uebertritte von mir" in
  the report folder "Sales" — newest day first, with a total row. Opening it needs no
  bookmark: Reports → Sales is reachable in the product.
- The same records as a list: "My handovers" on the takeover object, columns whom it
  moved from, to whom, and at when. The tab on the takeover object is the direct way to
  it: open it once, then pin the list in the Lightning menu "Pin list". The pin belongs
  to the person who looks at it, so every one of them pins once, and from then on that
  tab opens "My handovers" by default — no search, no bookmark.
- The takeover rows themselves: the tab "Uebergabes" on the takeover object, and the
  page "Austritt-Uebergabe Layout"; the fallback page is "Handover-Fallback-Responsibility Layout".
- On the moved records: three new boxes, readable by the sales people and by the person
  who runs the sweep, none of them writable by hand.

**Deliberately not in here**

- The sweep runs once an hour (next run 13:05 UTC on the release day), so the records
  move within the hour after the switch-off — not at the very moment IT switches the
  person off. If the moment itself is needed, the detection has to be reopened; a
  shorter interval does not get you there.
- Closed deals, contacts, cases and every other record: untouched, byte for byte.
- The overview is empty after the release. The takeover rows only exist once somebody
  really leaves; an empty overview is the correct state, not a fault.
- The start page stayed as it is. Which list opens on the takeover object is a personal
  setting: everyone pins "My handovers" once for themselves, and the release decided
  nothing about the start page for the whole team.
- Which people in production may read the new boxes is an assignment that was made at
  the release, not something an automated test decides on.

**Evidence**

- Validation before the org was touched: job 0Afg500000HG7i6CAD, green, 16 of 16 tests.
- Deploy to production: job 0Afg500000HG246CAD, 42 of 42 components, 0 errors.
- Read back in production after the deploy: 9 classes live, 4 permission sets live and
  assigned to 2 users each (8 assignment rows, `devops-agent@cline.de` and
  `meerwais.osmani.3ecaf61ebe28@agentforce.com`), both record pages, the list "My handovers",
  the report and its "Uebertritte von mir", and the six new boxes readable on customer and deal.
- The hourly sweep scheduled in production: "SCRUM-483 Departure Handover", `0 5 * * * ?`,
  next fire 2026-11-29T13:05Z, TimesTriggered 0 — the slot was checked against the 8
  schedules that exist in production, none of them uses it.
- Apex verdict in production: run 707g5000017Tdek — 16 of 16 methods, 0 failures, 0 skipped
  (SalesDepartureHandoverTest 7, SalesDepartureHandoverFlsTest 5, the two tester classes 2 + 2).
- Fallback person entered in production: FALLBACK-0000, id a0Ag5000005XV29EAG.
- Release tag release/2026-11-29-SCRUM-483 at commit 92a24ac (the release commit that carries
  `manifest/scr483-prod-release.xml`); this entry was pushed in the commit right after it.
- The table that recognises the sales people holds 0 rows in production, 2 in the test org
  — counted on the release day, not assumed.

## 26.11.2026 — The checks for the days-in-current-stage counter judge only their own work (SCRUM-482)

**What changes for you**
- The two automated checks for the days-in-current-stage counter decide their result
  only on opportunities and users **they create themselves**, under names you can
  recognise (TEST-SCRUM-482- on the deals, scr482fls- on the users). Neither one
  reads the deals or the people that happen to sit in one org any more.
- That is why an unrelated change can no longer turn this check red. The two times
  it cost us: a check that looked for one specific person who does not exist in
  production, and a production check that tripped because a technical account could
  see the deals but had not been given the new permission — which we then fixed by
  granting three technical accounts a permission no business reason asked for.
- The verdict is the same in the test org and in production, on any day: 6 test
  methods, 0 failures, in both. The older-than-30-days case is now proven by a fixture
  the test aged itself, Observed 40, not by counting the deals that happen to exist.

**Where you see it**
- In CI: the job "Apex tests independent of the org" is green on this head, and the
  Prod-Org drift gate ran its check-only validation against production.
- In the deploy report of this delivery: 5 methods, 0 failures, run in production.
- The list of open deals stuck over 30 days did not move. Counted on the release
  day: production 13 of 13 open deals, every one at 154 days; test org 58 of 89,
  day values 35 to 145.

**Deliberately not in here**
- Which real people in an org can read the counter stays a read-back you do when we
  release, not something an automated test decides on.
- The three technical accounts in production still hold the read-only permission.
  Nobody revoked them and nobody was newly granted: that decision is yours and it
  stands untouched.
- The counter itself, its formula, the read-only permission and the list are
  unchanged down to the byte: nothing a user sees has moved.

**Evidence**
- Deploy to production: job 0Afg500000HBLCDCA5 (2 of 2 components — one created, one
  replaced), preceded by the validate job 0Afg500000HBGywCAH green with 5 of 5 tests
  before the org was touched.
- Release tag release/2026-11-26-SCRUM-482 at commit 872520b.
- Second delivery, needed because production still held the 3-method class after the first
  one: deploy at 16:18:09Z (2 of 2 components, 0 errors), preceded by a green validate
  (RunRelevantTests, 4 of 4 tests), then 6 of 6 methods with 0 failures in production.
  Tag release/2026-11-26-SCRUM-482-r2 at commit 5784e46.
- Read back after the second delivery: the class live in production carries 4 methods,
  LengthWithoutComments 6965, the aged case present, against 3 methods and 4587 before it.
  Permission holders unchanged at 4 in the test org and 5 in production, none revoked.
- Both test classes read back live in production (query on ApexClass, 2 rows); the
  counts above were counted by the PO on 26.11.2026.

## 25.11.2026 — Every open deal shows how long it has sat in its stage (SCRUM-477)

**What changes**

- An open deal now carries the box „Tage jetzige Stage": whole days it has been sitting in the
  stage it is in now. A deal that reached its stage today shows 0, a deal nobody moved for five
  months shows 153.
- The number starts over at every stage change, forward as well as backward. Moving a deal from
  „Signing" back to „Proposal" begins again at 0.
- Nobody maintains it and nobody can write it: the value is there the moment you open the deal.
  Deals that already existed keep their real age, counted from the last time their stage really
  changed; deals whose stage never changed after they were created count from their creation.
- Finished deals - Closed Won and Closed Lost - never carry a number and can never reach the list.
- Nothing else happens: no email, no task, no automatic change, and no other box on the deal is
  touched because of this.

**Where you see it**

- In the opportunity record page, the box „Tage jetzige Stage" (the production Opportunity page
  layout).
- One overview for sales: the report „Chancen_Over_30_Tage" in the report folder „Sales". It lists
  the open deals that sat more than 30 days (31 and up) in their current stage, the longest stuck
  one first. The day count is the heading above each group of rows; the columns name the deal, its
  owner, its current stage and its amount.
- Anyone who can see the deal can see the number: in the production org the read right
  SCRUM477_CurrentStageDays_Read is granted read-only and assigned to 5 users -
  `devops-agent@cline.de`, `meerwais.osmani.3ecaf61ebe28@agentforce.com`,
  `integration@00dg500000dkttzeaf.com`, `insightssecurity@00dg500000dkttzeaf.com`,
  `epic.b2c4330b9cb1@orgfarm.salesforce.com`. No user, none of them, can change the number.
  The fifth was not in the first grant: that reader could open the deal and read its stage but not
  the counter, so it was added on the same day before the deal list went out - a viewer of a deal
  is never left out of the number.

**What is deliberately missing**

- **The list has never been opened.** The number of deals behind it was measured by query, not in
  the report: in production **13 of 31** deals qualify on 25.11.2026. The org's own copy of the
  report definition could not be read back this round - the retrieve by report name answers
  "cannot be found" for every live report in both orgs, so it proves nothing in either direction.
  The deployed definition was read from the merged source; the next pull request's Prod-Org Drift
  Gate is the org-side proof.
- **The 30-day edge is untested.** No deal sits at 30 or 31 days in either org - in production all
  13 stuck deals sit at exactly 153 days, in the test org the neighbouring values are 4 and 34.
  The deployed filter reads "greater than 30", so a deal at exactly 30 days must stay off the list
  and one at 31 days must appear; that behaviour has never been observed.
- **These counts move, the same day.** Test-Org: 61 of 157 deals. Prod-Org: 13 of 31. Stage work on
  other tickets put 15 test deals back to 0 within one day, so a count never travels as a constant
  - measure it again when you write it down.

**Evidence**

- Prod-Org deploys: field `0Afg500000H9YVJCA3`, Permission Set plus layout plus report
  `0Afg500000H9YgbCAF` (3 of 3 components), read-back class `0Afg500000H9YiDCAV`. The report could
  only be deployed after the field existed - the validate of phase 2 and 3 failed with
  "No such column" until it did.
- Read back in production by the PO on 25.11.2026, through the session of a user who holds the
  read right: field present (formula, number), granted read=true, edit=false, PermissionSetAssignment
  for `0PSg500000EuEcyGAF` = **5 rows** (the list above); 31 deals, 13 of them over 30 days in their
  current stage, 0 of those Closed Won or Closed Lost, 0 of 13 with a value more than one day off,
  13 of 13 on a record nobody edited for over 3 days.
- Second measurement the same day in Test-Org: 157 deals, 61 over 30 days, 15 at exactly 0 days
  (the reset after a stage change), 1 at 34 days and 13 at 4 days (the bracket pair for the
  threshold), 0 at 30 and 31.
- Release tag on the remote: `release/2026-11-25-SCRUM-477` - tag object `7c802ac`, pointing at the
  squash merge `d90fe6b`.

## 25.11.2026 — A converted lead hands its company size band to the customer (SCRUM-476)

**What changes**

- The customer record now has the same box „Company Size" as the lead, with the same four
  bands (`up to 10 employees`, `11 to 50 employees`, `51 to 250 employees`,
  `more than 250 employees`). Empty stays allowed.
- When a lead that carries a band is converted, the customer it lands on takes that band —
  a new customer always, an existing customer only while its own box is still empty. A
  customer that already has a band keeps it, even if the lead says something else.
- After that the band on the customer is maintained by hand. Later changes on the customer
  do not touch old leads, and a converted lead cannot be edited any more, so it cannot
  change the customer either.
- Nothing is backfilled: on 25.11.2026 the production org holds **13 customers, 0 of them
  carrying a band**. Only conversions from today on fill the box.

**Where you see it**

- In the first block of the customer page, directly under the customer name (item order in
  the production layout: `Name`, `Company_Size__c`, `Is_Key_Account__c`).
- Reading the band is granted by `SCRUM476_CompanySize_Read`, changing it by
  `SCRUM476_CompanySize_Set`; in the production org both are assigned to the same 2 users.

**What is deliberately missing**

- **Bulk conversions are not proven**: in the test org one conversion call with 20 or more
  leads failed (`LIMIT_EXCEEDED`), and 30 conversions in one transaction hit the SOQL limit.
  The cause is not yet tied to this change or to an older lead automation. Converting leads
  one by one, as colleagues do on the page, is covered by the tests.
- **The UI test of the conversion is not green**: the Playwright spec fails at finding the
  „Converted" status in the convert dialog — a defect of the test, not of the behaviour,
  which the Apex tests prove with real conversions.
- **A value outside the four bands is only refused in the page**: the field is not a
  restricted picklist, so code or data loads could still store another value.

**Evidence**

- Deploy jobs: field `0Afg500000H9D5tCAF` (1/1), both permission sets + `Account Layout`
  `0Afg500000H9DHBCA3` (3/3), handler + trigger + both test classes validated as
  `0Afg500000H9DaXCAV` (16/16 tests passed, 0 component errors) and quick-deployed as
  `0Afg500000H9DlpCAF` (4/4).
- Trigger read back in production: `LeadCompanySizeCarry` on Lead, status Active, next to the
  existing `LeadDuplicateGuard`.
- Permission set assignments read back: 4 rows — `SCRUM476_CompanySize_Read` and
  `SCRUM476_CompanySize_Set` each → `devops-agent@cline.de` and
  `meerwais.osmani.3ecaf61ebe28@agentforce.com`.
- Apex in production after the deploy, orgId `00Dg500000DkTtzEAF`: `SCRUM476CompanySizeTest`
  and `SCRUM476CompanySizeFlsTest` 16/16 passed (test run `707g5000016Ku0Y`); coverage
  `CompanySizeCarryHandler` 25/28 lines, `LeadCompanySizeCarry` 2/2.
- Merged to master as `04c815b` (PR #196); deployed by Claude Code on the user's explicit
  request, the permission set assignment was run by the user.

## 23.11.2026 — The lead record shows the company's size band (SCRUM-472)

**What changes**

- A lead can now say how big the company behind it is: one new box „Company Size" on the
  lead record, with exactly four fixed bands — `up to 10 employees`, `11 to 50 employees`,
  `51 to 250 employees`, `more than 250 employees`. Empty stays allowed and nothing is
  filled in for you: on 23.11.2026 the production org holds **22 leads, 0 of them carrying
  a size**.
- Choosing a band triggers nothing else — no email, no task, no change on any other record,
  and clearing a band is a change, never a deletion. This delivery contains no production
  code at all; the two Apex classes that were deployed are checks, not behaviour.
- No other lead field was touched: the box is a new field, no existing field was changed or
  repurposed, so no data moved anywhere.

**Where you see it**

- In the first block of the lead page, directly under the company name — the read-back from
  the production org shows the item order `Company`, `Company_Size__c`, `Title`.
- Anyone who may open a lead sees the band. Filling it in or changing it is granted by one
  permission set, `SCRUM472_CompanySize` (read + edit); it is assigned in the production
  org to 2 users, read back as 2 assignments.

**What is deliberately missing**

- Nobody has filled a band yet. Choosing a band stays a human decision.
- **Sorting or filtering by size is not usable yet**: no list view or report in the views you
  use today shows this column, so that part of the request is still open, not delivered. It
  needs one decision — which Lead views and reports get the column.
- **Rejecting a value outside the four bands is only enforced in the page**: the four bands
  are the field's own value list, so the UI accepts nothing else; there is no code behind it,
  and nothing outside the UI was tested against that.

**Evidence**

- Deploy jobs: field `0Afg500000H4rFFCAZ` (1/1 component), permission set + Lead layout
  `0Afg500000H4rS9CAJ` (2/2, 0 errors), the two test classes `0Afg500000H4quICAR` (2/2).
- Field read back in production: `Lead.Company_Size__c` exists as a picklist with exactly the
  four bands (`up_to_10`, `11_to_50`, `51_to_250`, `more_than_250`), no default, blank
  allowed (`scripts/fls-check.sh Lead Company_Size__c Prod-Org`, step 1).
- Field read through a real session in the production org: `SELECT Id, Company_Size__c
  FROM Lead` returns **22 rows** without „No such column"; `Company_Size__c != null` returns
  **0 rows**.
- Permission set assignments read back: 2 rows for `SCRUM472_CompanySize` →
  `devops-agent@cline.de` and `meerwais.osmani.3ecaf61ebe28@agentforce.com` (step 3 of the
  same command).
- Apex in production, orgId `00Dg500000DkTtzEAF`: `SCRUM472CompanySizeTest` 5/5 passed,
  `SCRUM472CompanySizeFlsTest` 3/3 passed.

## 23.11.2026 — The customer record shows a „Key Account" mark (SCRUM-471)

**What changes**

- A customer can now be marked as a key account with a simple yes/no box on the customer
  record. New customers start as „No", and customers that already existed were „No" as well:
  on 23.11.2026 the production org holds **13 customers, 0 of them marked**.
- Setting or clearing the mark triggers nothing else — no email, no task, no change on any
  other record. This delivery contains no code at all; that is why nothing else can happen.
- One side effect of putting the mark onto the page layouts: on the Marketing customer layout
  the „Submit" button is available again (it had been hidden there in production, and the
  layout that carries the mark no longer hides it).

**Where you see it**

- In the first block of the customer page, directly under the customer's name — above the
  fold on all four customer layouts (default, Sales, Support, Marketing).
- Anyone who may open a customer sees the mark. Changing it is granted by two permission
  sets, `SCRUM471_KeyAccount_Read` and `SCRUM471_KeyAccount_Set`; both are assigned in the
  production org, 4 assignments read back.

**What is deliberately missing**

- Nobody has marked a customer yet. Marking stays a human decision; the mark being there
  marks nothing by itself.
- The half that says „only people who may edit customers may change the mark" is deployed but
  **not yet provable**: the production org has no customer colleague with a restricted licence
  — 9 users, of whom only 2 are people, both System Administrators, and the org has no Sales
  or Service members at all (`UserRoles` returned 0 rows). So both permission sets went to the
  same two people. As soon as a restricted sales colleague is added to the org and gets the
  Read set without the Set set, that promise becomes testable.

**Evidence**

- Deploy jobs: field `0Afg500000H3dXhCAJ` (1/1), both permission sets + the 4 customer
  layouts `0Afg500000H3duHCAR` (6/6, 0 errors), the two test classes `0Afg500000H3dz7CAB`.
- Field read back in production: `Account.Is_Key_Account__c` exists as yes/no, default „No".
- Field read through a real session: `SELECT Name, Is_Key_Account__c FROM Account` returns
  **13 rows** without „No such column"; `Is_Key_Account__c = true` returns **0 rows**.
- Permission set assignments read back: 4 rows — `SCRUM471_KeyAccount_Read` /
  `SCRUM471_KeyAccount_Set` → `devops-agent@cline.de` and
  `meerwais.osmani.3ecaf61ebe28@agentforce.com`.
- Apex in the production org (one class per run, orgId `00Dg500000DkTtzEAF`):
  `SCRUM471KeyAccountTest` 4/4 and `SCRUM471KeyAccountFlsTest` 4/4, 0 failures.
- Release tag: `release/2026-11-23-SCRUM-471`.

## 22.11.2026 — Der bevorzugte Kontaktweg am Kontakt ist da: Telefon, E-Mail oder Brief — von Hand gepflegt, sichtbar direkt neben Telefon und E-Mail (SCRUM-470)

**Was sich aendert**
- Auf jedem Kontakt laesst sich jetzt eintragen, wie diese Person am liebsten erreichbar ist: per Telefon, per E-Mail oder per Brief.
- Die Angabe wird von Hand gepflegt. Es laeuft nichts automatisch: kein Hinweis, keine Mail, keine Aenderung an anderer Stelle.
- Wer nichts eintraegt, aendert nichts: Ein leeres Feld ist gueltig und zaehlt fachlich als „keine Praeferenz“ — bisher noch niemand gefragt.

**Wo man es sieht**
- Auf der Kontaktseite im Bereich „Contact Information“, direkt unterhalb der E-Mail-Adresse (im Test-Org-Rendering gemessen: gleiche Spalte, 48 Pixel unter „Email“). Vor dem Anruf also in Sekunden sichtbar, welcher Weg gewuenscht ist.
- Sichtbar und bearbeitbar fuer Vertrieb und Service; fuer alle übrigen Nutzer bleibt der Wert unsichtbar — das ist in Prod per Test abgesichert, nicht nur angenommen.

**Gemessen in der Prod-Org am 22.11.2026 (Fakten aus dem DevOps-Release-Kommentar auf SCRUM-470)**
- Prod-Deploy `0Afg500000H3X7JCAV`: Succeeded, 5 Komponenten (Feld, Permission Set, Layout, 2 Testklassen), 0 Fehler.
- Permission Set `SCRUM470_ContactContactWay` in Prod an 2 Nutzer vergeben und zurueckgelesen (2 Zeilen).
- Apex-Tests in Prod: 11/11 gruen, inklusive Negativtest (Nutzer ohne Permission Set kann den Wert nicht sehen).
- Datenstand: 20 Kontakte in Prod, 0 mit eingetragener Option — vor und nach dem Deploy unveraendert.

**Was bewusst nicht darin ist**
- Kein Nachtrag fuer Bestandskontakte: das Team pflegt die Option bei Gelegenhheit nach (Geschaeftsentscheidung des Auftraggebers).
- Keine Spalte in der Kontakt-Listenansicht „All Contacts“ — das ist die Folgeticket SCRUM-541 (noch nicht gebaut).
- Cosmetischer bekannter Mangel: Der Wert „Letter“ wird in der deutschen Oberflaeche englisch angezeigt, „telefon“ und „email“ sind deutsch — bei der PO-Abnahme als unkritisch vermerkt, Korrektur mit der Metadaten-Pflege oder in einem Folgeticket.

**Deploy-ID**
Prod-Deploy `0Afg500000H3X7JCAV` (22.11.2026), Release-Tag `release/2026-11-22-SCRUM-470` (Commit `f9708a9`, remote verifiziert am 19.12.2026). Details in den Jira-Kommentaren 23759 (Merge), 23760 (PO-Abnahme) und 23761 (Prod-Release) auf SCRUM-470.

*(Eintrag nachgereicht am 19.12.2026 durch den PO: die Regel „Eintrag vor Ticket-Schluss“ war beim Release am 22.11. nicht beachtet worden.)*

## 01.11.2026 — Every open Opportunity shows its outstanding follow-ups by itself (SCRUM-459, Fix SCRUM-460)

**What changes**

- A follow-up obligation is now a record of its own: it carries its due date, the next action
  as a short text, whether it is still outstanding or already completed, and the date it was
  completed.
- Six values on the Opportunity are **calculated on their own** — nobody types them and nobody
  can: follow-up required, the date of the next planned follow-up, how many obligations are
  already overdue, the date of the last completed customer interaction, the follow-up status
  (Up to Date / Due Soon / Overdue), and "needs management attention". The last one fires only
  when the expected revenue is **strictly above 50.000 EUR** and at least one obligation is
  overdue — exactly 50.000 EUR does not fire.
- An obligation whose due date is **today** counts as Due Soon, not Overdue; Overdue means the
  date has fully passed. An obligation without a due date is outstanding but never overdue.
- An opportunity that was won or lost leaves the monitoring and its values are cleared.
- The fix that belongs to this delivery: **the record pages**. Before it the follow-ups existed
  only in a list view — a sales representative could neither see the monitoring values on the
  opportunity nor open an obligation to complete one. Now both pages exist.

**Where you see it**

- On the opportunity: a section "Follow-up Monitoring" with the six values, all read-only, on
  the record page — next to the sections that were already there.
- On the obligation: its own record page with due date, next action, status, completed date and
  the opportunity — a sales representative completes an obligation right there.
- In the list view "Follow up Monitoring".

**What is deliberately not in there**

- **There is no shortcut on the opportunity that creates a new follow-up obligation.** The
  obligation is a separate record and gets its own record page. A decision was taken on
  20.11.2026 to keep it out; if the sales team wants a shortcut, it has to be asked for as new
  work.
- **The production org has no follow-up data yet**: 0 obligation records exist, so 0 of the 31
  opportunities in the production org show a follow-up value today. The feature is live, the
  data starts with the first obligation a sales representative records.

**Evidence**

- Released to the production org on 01.11.2026 with PR #181 (merge commit `f4fb858`), carried by
  the release tag `release/2026-11-01-SCRUM-459`.
- Read back in the production org by the PO on 20.11.2026: the opportunity layout carries the
  section "Follow-up Monitoring" with exactly the six fields, every one read-only; the sections
  that were there before are intact (Opportunity Information 18 fields, Discount Approval 8,
  Risk Level 6); the obligation object has its own record page with due date, next action, status,
  completed date and the opportunity settable by hand; 0 obligation records and 0 of 31
  opportunities carry a follow-up value.

## 23.10.2026 — A contact person who left the company stays in the record, but stands out (SCRUM-453)

**What changes**

- A contact person can now be marked as **"has left the company"** together with the date
  they left. The person is **not deleted and not deactivated**: their cases, opportunities and
  activities stay reachable and still name them, so the history of a customer stays readable.
- The mark is not a hidden value: it shows on the contact record, in the contact lists, and —
  when the service team opens a case of that person — **on the case page itself**, as a line
  "Austritt – not there any more (date)". Nobody has to open the contact first.
- The newsletter agreement of that person and the date of the agreement are **left untouched**
  by the mark. Marking someone does not cancel what they once agreed to.
- For the account managers there is a new overview **"Kunde ohne Kontaktperson"**: it lists
  exactly those customers whose *every* contact person has left, with customer name, account
  owner and the date the last one left. A customer that still has one person who is still
  there is not listed, and neither is a customer that never had a contact person.
- Clearing the mark needs a right of its own, which is meant for team leads only. Setting the
  mark is normal work for sales and service. Nothing is ever deleted by this feature.

**Where you see it**

- On the contact: the mark and the leaving date, on the record page and in the contact lists.
- On a case of that person: the indicator line on the case page.
- In the report **"Kunde ohne Kontaktperson"**, in the report folders, for the account
  managers.

**What is deliberately not in there**

- **The newsletter still reaches such a person.** The mark is visible where the recipients are
  picked, but taking the person out of the recipient list is a separate piece of work
  (SCRUM-454) and is not live yet.
- **Nothing happens on its own**: no email, no task, no reminder is created when somebody is
  marked.
- **The overview is empty today.** In the production org 0 of 20 contact persons carry the
  mark, so the overview lists 0 customers. The feature is live, the data is not — the first
  person a team lead marks is the first row.
- **The order "oldest leaving date first" has never been seen.** Only one customer in the test
  org matches the overview filter, so the sorting could not be observed anywhere yet. It needs
  two customers whose contact teams left on different dates before anyone can confirm it.
- **Nobody is blocked from clearing the mark today.** The undo right is currently held by both
  people who work in the org; it becomes a real restriction as soon as a sales or service
  colleague is added.

**Evidence**

- Released to the production org on 23.10.2026: fields 5/5, referencing 12/12 (layouts, lists,
  the overview report), Apex handler and guard trigger; release tag
  `release/2026-10-23-SCRUM-453` → commit `19ff1b6`.
- Read back in the production org by the PO on 23.10.2026: the two contact fields, the three
  per-customer figures and the case indicator are present; the leaving date is readable
  through a real production session; the overview report is live; 0 of 20 contact persons
  marked, 0 customers in the overview.
- Measured in the test org before the release: 3 marked contact persons (all left 01.10.2026),
  6 cases carrying the indicator, 1 opportunity still attributable to a marked person,
  0 feed entries and 0 tasks created by the mark, 1 customer in the overview and 1 correctly
  excluded.

## 19.10.2026 — Maintenance contracts show their dates and what is still ahead (SCRUM-451)

**What changes**

- A customer now records **when the maintenance contract started and when it ends**. Only a
  team lead can write those two dates and the contract flag; the service team and sales see
  them but cannot change them, and an attempted change leaves the stored value untouched.
- On the customer the remaining time is written out in whole calendar days — "in 44 days",
  "ends today", "expired" — recalculated every time the customer is opened. A contract that
  has already run out says so and never shows a negative number of days. A contract ending
  today still counts as a maintenance customer on that day; it is expired from the next day
  on.
- An expired contract no longer counts as a maintenance customer: on the cases of that
  customer the existing SCRUM-431 indicator switches from "Ja" to "Nein", so the service team
  stops treating an out-of-contract customer as a contract customer.
- A contract customer **without** an end date keeps behaving exactly as before: it still counts
  as a maintenance customer, on the customer and on its cases, and it never appears in the
  sales overview. Recording an end date before the start date is refused at the save.

**Where you see it**

- On the customer record: contract start, contract end, remaining days, and a status sentence.
- On the case: the existing maintenance-contract indicator, now following the dates instead of
  the raw flag.
- Sales: the report "Wartungsvertrag Renewals 3M" lists every customer whose contract ends
  within the next three months — customer, end date, account owner, soonest first. Already
  expired contracts and customers without an end date are not in it.
- Service: the morning report "Morgen UEbersicht Vertragskunden" now counts only customers that
  still count as contract customers.

**Deliberately not in there**

- Nothing announces itself. No email, task, reminder or notification is created or sent — the
  overview is the only mechanism, and sales still has to pick up the phone.
- **In the production org there is nothing to see yet: no customer has a contract recorded.**
  0 of the production customers carry a contract end date, so the renewal overview is empty
  today and the indicator change cannot be observed on a real case. The feature is live, the
  data is not — the first customer a team lead dates is the first one you can watch.
- The contract document itself stays where it is today: no attachment, no contract management,
  no automatic renewal and no automatic flagging of customers.

**Evidence** — production deploy jobs `0Afg500000FyKcjCAF` (2/2 dates), phase 2 derived 6/6,
full set 15/15 Succeeded, Apex test classes 2/2 and 1/1; release tag
`release/2026-10-19-SCRUM-451` at commit `d84d1e6` (tag object `d162659`). Measured in the
production org on 19.10.2026: both dates and the four derived fields present on `Account`,
`Case.Wartungsvertrag_Anzeige__c` present, both reports present, 4 Permission Set assignments
(2 sets to 2 users, active, not revoked), the end date read back through a real production
session. 0 of the production customers carry a contract end date — 0 customers expected in the
19.10.–19.01. window and 0 rows in the overview, so expectation and observation agree at zero;
the counting itself is proven only in the test org (1 customer in the window today).

## 18.10.2026 — Opportunities at risk flag themselves (SCRUM-449)

**What changes**

- Every open opportunity now carries a risk level — Low, Medium or High — and
  one sentence that says *why*: whether the problem is inactivity, an
  unrealistic close date, or a step back in the sales process. You no longer
  have to open each deal and ask a sales representative.
- The record also shows how many days the deal has gone without a change, and
  when it was last assessed.
- All 13 open opportunities in the production org are flagged **High** today —
  every one of them already has a close date in the past. That is the number
  you should see when you look at the org now.
- A deal that recovers loses its flag; a closed deal (Won or Lost) carries
  none. Nobody — not a sales representative — can set or clear a level by hand:
  the system writes it, and attempts to edit it are refused.

**Where you see it**

- Directly on the opportunity page, in the section that was added to the
  standard opportunity layout.
- Org-wide in the list view and the report "Hoeh Risk Chancen" — you can
  list all High-risk open deals in one place, which is how coaching gets
  prioritised.

**Deliberately not in there**

- Deals that only age are re-assessed by the nightly run at 04:00 local org
  time, not during the day. A deal nobody touches keeps its last assessment
  until that run.
- The boundary case "moved back by exactly one stage" has no example in the
  production org yet — no production deal has ever moved backwards by one.
  That half of the rule is proven only in the test org, so watch it the first
  time a real deal steps back one stage.
- Risk levels say nothing about *why a deal was lost*; they mark where
  attention is due, not an outcome.

**Evidence** — production deploy job 0Afg500000Fwz8vCAB (2 of 2 components,
0 errors), release tag release/2026-10-18-SCRUM-449 at commit c129b6e.
Measured in the production org on 18.10.2026: 13 open records, 13 carrying a
level, 13 at High, 13 with an assessment timestamp, 13 with a change anchor;
0 of the closed records carry a level.

## 14.10.2026 — Gross Discounts need the Manager's Approval before a Deal is won (SCRUM-445)

**Was sich aendert**

- Every opportunity now carries the **discount offered to the customer, in percent**.
  You type it in once; it is shown on the deal and every colleague in sales can see it.
- **Up to and including 15 %** nothing changes for you: you close the deal as won on your own.
- **Above 15 %** the deal can no longer be closed as won. Your **direct manager** gets an
  approval request — no separate email from you, the manager is informed on the record itself.
  Once the manager approved, closing as won works.
- **Above 25 % is refused outright** — even an approval does not open the way. A discount that
  high never reaches the customer.
- A manager who **rejects** has to give a short reason. The deal stays blocked, and you see
  who decided, when, and why — so you can renegotiate with the customer.
- **Raise the discount after an approval and the approval no longer counts** — a new one is
  requested. **Lower it and the approval still counts**, nobody has to approve again.
- Sales management sees **all deals currently waiting for an approval, with how long each has
  been waiting** (counted from the moment the approval was requested). An approval that sits
  around for days is visible as such.
- Only **you (the owner) and sales management may change the discount**; every other colleague
  can look but not touch.

**Wo man es sieht**

- On the deal itself: a "Discount Approval" section on the detail page — discount in %,
  approval state, waiting time, decision and reason.
- In the list **"Discount Approval Waiting"** on the Opportunities tab: everything waiting,
  with the waiting time.

**What is deliberately NOT in here**

- Deals that are **already won or lost were not touched** — no discount, no approval state
  on them. The rule applies to everything that gets closed from now on.
- There is no renegotiation screen beyond showing the decision and the reason — you talk to
  the customer yourself.
- The discount is a percentage of the deal. Absolute amounts and price calculations stay as
  they are.

**Beleg (Prod-Org, read back by the PO on 14.10.2026)**

- Release tag `release/2026-10-14-SCRUM-445` (tag object `36e78bc`, target `0d5a379`, parent
  = squash merge `2696e6c` of PR #166).
- 8 of 8 Opportunity fields present in Prod (`FieldDefinition` query): `Discount_in_Pct__c`,
  `Discount_Approval__c`, `Approval_Requested_On__c`, `Approval_Decided_On__c`,
  `Approval_Decided_By__c`, `Approved_Discount_Value__c`, `Rejection_Reason__c`,
  `Approval_Waiting_Days__c`.
- 7 Permission Sets exist in Prod, **all 7 assigned to both Prod users** (14 assignment rows,
  queried by PS name) — the feature is not only deployed, it is reachable.
- `Discount_Approval__c` is editable **only** via `SCRUM445_Discount_Manager`; the read-only
  set grants viewing — a sales rep cannot set "Approved" themselves.
- Deploy jobs: phase 1 `scr445-phase1-fields.xml`, phase 2 `scr445-phase2-referencing.xml`
  (12 components), `scr445-systemps.xml`, `scr445-rework-446-447.xml`, phase 3 test classes.
- **Open item, not part of this release:** SCRUM-448 — 6 Apex test methods still carry
  Test-Org usernames and fail in Prod, which keeps the Prod-Org Drift Gate red. The feature
  itself is live and permission-verified; the gate re-greens when SCRUM-448 is fixed.


## 12.10.2026 — Kundansatisfaction mandatory at closing + Aergersignal at the customer (SCRUM-442)

**Was sich aendert**
- Schliessenem Servicefall now requires a **Kundansatisfaction from 1 to 5**
  (1 = very dissatisfied, 5 = very satisfied). A Case cannot be closed without it —
  the save is refused and the Case remains open. This also holds for **every** closing
  path (console, REST/CLI, queue paths), not just the UI.
- A score of **1 or 2** counts as dissatisfied. The responsible customer representative
  then receives an **automatic reminder** to contact the customer, due within **2 working
  days** of the closing — on the record page, not via an email that could get lost.
  A Case that is reopened and closed again reminds **only once**, never twice.
- At the customer himself, the Sales department now sees the **average satisfaction over
  the last 3 months** and an up-front indicator: `OK`, `Ärger` or `Kein Daten`.
  `Ärger` = average below 3.0 **or** at least one score 1/2 in that window. A customer
  without any closed Case in the window shows `Kein Daten` — never a fake "satisfied".
- The Sales management gets an **overview of exactly the dissatisfied customers**
  (Report `Miserable_Kunde_Satisfaction`), showing customer, score and the period it
  was measured over.
- **Sales can see the satisfaction, but cannot change it.** Only Service colleagues
  record a score. The score is never shown to the customer himself, to an external
  party, or on a public page.

**Wo man es sieht**
- On the Case: field `Customer_Satisfaction__c` (1–5) plus the reminder Task.
- On the Account: `Satisfaction Ø (3 Monate)`, `Satisfaction min (3 Monate)`,
  `Ø-Fenster seit`, `Cases in Ø-Fenster`, `Status ärger?` — in the Account layout.
- Report `Sales/Miserable_Kunde_Satisfaction` for the department overview.

**What is deliberately not in here**
- No email surveys to customers, no management analytics (stated out of scope).
- **Old closed Cases keep no score.** 23 Cases in Prod were closed before this release
  and carry none. The rule that a closed Case must carry a score now also blocks *editing*
  those old Cases (owner change, priority change, related-record edit). Backfilling old
  Cases is **not** part of this story — if the staff must edit old closed Cases, that needs
  a new story. Flag it to the requester: business consequence, not a defect.
- The Prod org starts with **no satisfaction data at all** (0 closed Cases with a score).
  The overview is empty until the first Case is closed with a score — agreed behaviour,
  not a failure.

**Beleg (Deploy-IDs, own read-backs)**
- Prod-Org deploy 2026-10-12, 6 phases: `0Afg500000FlxKACAZ` (6 CustomFields),
  `0Afg500000Fm23hCAB` (Validation Rule + 3 Permission Sets + 2 Layouts + 3 Apex + Trigger),
  `0Afg500000Fltq2CAB` (5 Account fields + Report).
- Prod Apex tests: run `707g500000qJpWr`, 19/19, Pass Rate 100 % — incl. the negative
  permission tests (field invisible without the Permission Set, write refused for the
  Sales shape).
- PO read-backs in Prod-Org (2026-10-12): field present as Picklist; all 5 Account fields
  present; Validation Rule `Case.Customer_Satisfaction_PflichtBeiClosed` Created;
  Report present; **6 Permission Set assignments = 3 Permission Sets × 2 users** —
  the deployed-but-assigned-to-nobody trap is not present.
- Tag `release/2026-10-12-SCRUM-442` → master commit `f1d3ba1` (verified on the remote).

## 10.10.2026 — Rückrufwunsch bei Opportunities festhalten (SCRUM-440)

**Was sich aendert**
- Bei einer Opportunity can du jetzt blose ein **Rueckruf gewünscht** — wie bei
  einem Kunden ein Anruf ihm wishes — und **Rueckruf am**, um wann. Two new
  Inputfields on the Opportunity itself; du musst es nicht mehr in the
  Description oder im Comment lost.
- Saves it with the Checkbox set but **without** a Rueckruf date, or with a date
  that is **now or in the past**, the save is rejected with the message
  „Bitte einen Rückruftermin in der Zukunft angeben.“ Nothing gets stored, so no
  Rückruf can slip in without a time.
- Saves it with a valid future date, the System creates an **own Task**
  (Aufgabe) for the Owner of the Opportunity: Subject „Rückruf: “ plus the
  name of the Opportunity, due date = the Rückruf date, priority **Hoch**.
  The Rückruf therefore exists as a work item, not only as a note.
- Changes the date later, the **existing** Task is updated — never a second one.
  Du will never see the same Rückruf twice.
- Unchecks the Checkbox, the open Task is set to **Deferred** and **not deleted**:
  the Rückruf is parked, it is not lost. (The Task status „Abgebrochen“ does not
  exist in the System; Deferred carries the business meaning.)

**Wo man es sieht**
Opportunity → Detailpage → the two fields in the Detail-Section (both as Edit
items). The Task appears in the Task-Overview of the Owner of the Opportunity,
linked to the Opportunity — the Teamleitung sees the open Rückrufe there.

**Was bewusst nicht drin ist**
- **A newly created Opportunity that already has the Checkbox set gets no Task.**
  The Task is created when an **existing** Opportunity is saved with the wish —
  the normal flow, when the Rückruf is agreed during the negotiation. A rep who
  notes the wish already at the creation of the Opportunity sees no Task.
  Tracked as [SCRUM-441](https://meerwaisosmani.atlassian.net/browse/SCRUM-441),
  its own story — not part of this delivery.
  **Corrected 30.11.2026:** that gap was closed by SCRUM-441 and is now live in
  production — a Task exists already when the record is created. See the entry
  dated 30.11.2026 at the top of this file.
- No E-Mail reminders, no Reports, no Dashboards — out of scope by the story.
  The Rückruf shows up as a Task; nothing will ping the rep on its own.
- The two fields are visible and editable only for the entitled personal
  (Vertriebs and Vertriebsleitung, via the Permission Set
  `SCRUM440_Rueckrufwunsch`). For everyone else the Opportunity stays as before.

**Deploy-ID**
Fields `0Afg500000FjWuLCAV` (2/2); Validationrule-Pair, Permission Set,
Handler & Trigger `0Afg500000FjSXOCA3` (5/5); Opportunity Layout
`0Afg500000FjWzBCAV` (1/1); Apex test classes `0Afg500000FjX41CAF` (3/3).
Apex tests in Prod: Run `707g500000pfYbd`, 7/7 Pass, Fail Rate 0 %.
Release-Tag `release/2026-10-10-SCRUM-440` on Commit `ea6fcb6`, 10.10.2026.

**Live-Beleg (PO-Read-back in Prod, 10.10.2026)**
Both fields present on Opportunity in Prod-Org (`sf sobject describe -o Prod-Org
-s Opportunity`: 12 custom fields, among them `Rueckruf_desired__c` and
`Rueckruf_am__c`). Permission Set `SCRUM440_Rueckrufwunsch` present and
**assigned to 2 users** (`devops-agent@cline.de` and the Prod end user) — read
back via `PermissionSetAssignment WHERE PermissionSetId = '0PSg500000DQaYDGA1'`.
Both fields read through a real session: `SELECT Id,Name,Rueckruf_desired__c,
Rueckruf_am__c FROM Opportunity LIMIT 2 -o Prod-Org` → values returned (false /
null), no „No such column“. Behaviour (create/update/defer) measured live in
Test-Org before the release: 1 Task per Opportunity, no duplicate on a second
date change, Deferred on uncheck.

## 06.10.2026 — SLA-Überwachung & automatische Eskalation für offene Servicefälle (SCRUM-438, mit Fix SCRUM-439)

**Was sich aendert**
- Jeder Servicefall trägt jetzt ein **SLA-Ziel**: je nach Priorität (High = 4 Stunden, Medium = 1 Werktag, Low = 3 Werktage) und mit **25 % kürzer** für Premium-Kunden. Die Zielzeit wird beim Anlegen des Falls automatisch berechnet und bei einer Prioritätsänderung neu abgeleitet — bereits verstrichene Bearbeitung zählt mit.
- Der Fall zeigt laufend seinen **SLA-Status**: *Im Zeitplan* → *Gefährdet* (weniger als 20 % Restzeit) → *Überschritten*.
- Läuft ein Fall über die Zielzeit hinaus, wird er **automatisch eskaliert** (Stufe 1), und nach weiteren 4 Stunden ungelöst auf **Stufe 2**. Ein abgeschlossener Fall eskaliert nicht mehr.
- Die SLA-Uhr **läuft nur, solange der Fall bearbeitet werden kann**. Steht er auf *Warten auf Kunde*, bleibt die Uhr stehen — die erreichte Eskalationsstufe bleibt dabei erhalten, bis er wieder aufgenommen wird.
- Die Prüfung läuft automatisch im Hintergrund (stündlich) und bleibt auch bei **vielen gleichzeitig offenen Fällen** zuverlässig, ohne die Performance zu belasten (mit Fix SCRUM-439).

**Wo du es siehst**
- Auf der **Falldetailseite**: neue Felder *SLA-Zielzeit*, *SLA-Status*, *Eskalationsstufe* (Keine / Stufe 1 / Stufe 2), *Letzte SLA-Prüfung* und Checkbox *SLA-überschritten* — für Service-Mitarbeitende und -Leitung mit den Service-SLA-Rechten.

**Was bewusst noch fehlt**
- Der Statuswert *Warten auf Kunde* im Status-Picklist ist **noch nicht in der Production-Org** angelegt (UI-Setup, kein Release-Blocker). Die SLA-Logik ist davon unabhängig vollständig aktiv; ohne den Picklist-Wert lässt sich die Pause nur über einen Apex-getriebenen Record testen, nicht über einen echten UI-Record.
- **Werktag = Mo–Fr, ohne Feiertagskalender.** Wer Feiertage als Nicht-Werkstage behandeln will, meldet das separat.

**Beleg**
- Prod-Deploy-Tag `release/2026-10-06-SCRUM-438` @ `3b36e31` — 06.10.2026, Prod-Org `00Dg500000DkTtzEAF`, 3 Phasen (Felder, referenzierende Komponenten, Apex-Tests 26/26). Read-back in Prod: 7 SLA-Felder via `sf sobject describe Case` + beide Permission Sets 4/4 `PermissionSetAssignment`.

---

## 04.10.2026 — Wiederkehrende Servicefälle eines Kunden automatisch erkennen (SCRUM-437)

**Was sich ändert**
- Ein Servicefall erkennt jetzt **automatisch**, ob derselbe Kunde in den letzten **30 Tagen** bereits **mindestens zwei weitere Fälle** mit demselben Anliegen hatte — ohne dass du die Historie mühsam selbst durchsuchst. Dafür trägst du auf jedem Fall eine **Problemkategorie** ein (*Technischer Defekt, Login/Zugang, Rechnung, Lieferung, Vertrag, Sonstiges*).
- Passt die Regel, werden auf dem Fall markiert: **Wiederkehrendes Problem = Ja**, dazu **Anzahl ähnlicher offener Fälle** (wie viele der ähnlichen Fälle gerade noch offen sind) und **Letzter ähnlicher Fall** (ein Klick auf die Fallnummer direkt zum vorigen Fall).
- Alle Fälle derselben Serie (gleicher Kunde, gleiche Kategorie) tragen dabei eine gemeinsame **Problemserie-Kennung** — auf der Falldetailseite siehst du in der neuen Sektion **„Problemserie“**, welche anderen Fälle dazu gehören.
- Neue Fälle gleicher Kategorie hängen automatisch an die bestehende Serie; änderst du die Kategorie eines Falls, wird die Serien-Zuordnung **neu bewertet**.
- Mehrere gleichzeitig angelegte Fälle werden **korrekt gemeinsam verarbeitet** (keine pro-Fall-Suche, keine doppelte Serienzählung).

**Wo man es sieht**
- Servicefall → Detailseite → Sektion **„Problemserie“**: Problemkategorie (einziges manuelles Feld), Wiederkehrendes Problem, Anzahl ähnlicher offener Fälle, Letzter ähnlicher Fall (klickbar).

**Was bewusst NICHT drin ist**
- **Keine Bestandspflege:** die heute in Prod vorhandenen 26 Fälle tragen keine Problemkategorie und bleiben „Wiederkehrendes Problem = Nein“ — die Erkennung wirkt erst ab dem ersten neu angelegten Fall mit Kategorie. Ein Nachtragen ist keine Migration, sondern eine Datenpflege (bewusst nicht automatisch).
- **„Ähnlich“ ist streng definiert:** gleicher Kunde (Account) **und** gleiche Problemkategorie — kein Freitext-Vergleich über die Betreff-Zeilen.
- **Schwellen sind fix:** 2 weitere Fälle, 30 Tage, offen oder in dem Fenster geschlossen. Anderes Verhalten wäre eine eigene Folgeanforderung.
- **Keine Benachrichtigung:** es kommt keine Mail oder ein Task — die Erkennung siehst du auf der Falldetailseite.

**Deploy-ID**
3-Phasen-Prod-Deploy (2026-10-04): Phase 1 Deploy-Job `0Afg500000FVhcjCAD` (11/11 Komponenten, 0 Fehler, 0 Warnings), Phase 2 beide Berechtigungsgruppen je an **2 Prod-Nutzer** zugewiesen (4/4 `PermissionSetAssignment`), Phase 3 Apex-Tests getrennt in Prod: `SCRUM437ProblemSerieTest` + `SCRUM437ProblemSerieFlsTest` = **11/11 Pass, 100%** (Run `707g500000oPqOI`). Release-Tag `release/2026-10-04-SCRUM-437` auf Commit `83f393b`, PR #157.

**Live-Beleg (PO-Read-back in Prod, 04.10):** alle **5 Case-Felder** in der Prod-Org mit korrektem Shape vorhanden (Read-back via `FieldDefinition`-SOQL); beide Berechtigungsgruppen mit je **2 Zuweisungen (4/4)** an End-Nutzer und Betriebs-Nutzer — ohne sie wäre außer einem Admin niemand die Felder (Read-back via `PermissionSetAssignment`); Trigger `CaseProblemSerieTrigger` aktiv auf Case und Handler `CaseProblemSerieHandler` anwesend (Read-back via Tooling `ApexTrigger`/`ApexClass`); Release-Tag `release/2026-10-04-SCRUM-437` auf Remote `origin` vorhanden (Read-back via `git ls-remote --tags`).

## 03.10.2026 — Automatische Wiedervorlage für länger unaktive Servicefälle (SCRUM-436)

**Was sich ändert**
- Ein Servicefall, der **länger unaktiv bleibt**, kommt jetzt von selbst wieder auf den Tisch des zuständigen Mitarbeiters — er gerät nicht mehr in Vergessenheit. Dafür zeigt die Falldetailseite vier neue Werte: **Letzte relevante Bearbeitung** (wann zuletzt ein Mitarbeiter den Fall wirklich bearbeitet hat), **Wiedervorlage erforderlich** (Ja/Nein), **Wiedervorlage am** (Zeitpunkt der ausgelösten Wiedervorlage) und **Anzahl Wiedervorlagen** (wie oft der Fall schon einmal wieder auf den Tisch kam).
- Die Wiedervorlage entsteht **automatisch, in der Nacht**: ein regelmäßiger Lauf prüft **alle** offenen Fälle gleichzeitig. Liegt ein Fall länger als **3 Werktage** ohne relevante Bearbeitung, wird „Wiedervorlage erforderlich" auf **Ja** gesetzt und „Wiedervorlage am" gefüllt.
- Fälle mit Priorität **High** werden bereits nach **1 Werktag** wieder vorgelegt — dringende Themen warten nicht so lange.
- Was als „relevante Bearbeitung" zählt: eine Antwort im Fall, eine Statusänderung, ein neuer Kommentar. Solche Handlungen setzen die Uhr **zurück**; der Countdown beginnt von vorn, erst wenn wieder Ruhe einkehrt.
- Ein **geschlossener Fall** wird nie wieder vorgelegt.

**Wo man es sieht**
- Servicefall → Detailseite → die vier Felder: **Letzte relevante Bearbeitung, Wiedervorlage am, Wiedervorlage erforderlich, Anzahl Wiedervorlagen** (im Fall-Layout, für Service-Mitarbeitende lesbar).

**Was bewusst NICHT drin ist**
- **„Warten auf Kunde" pausiert die Wiedervorlage aktuell noch nicht:** Der Fallstatus „Warten auf Kunde" existiert in der Org heute noch nicht (Status-Liste: Neu / In Bearbeitung / Eskaliert / Geschlossen). Die Logik dafür ist aber bereits verankert und **schaltet sich automatisch ein**, sobald dieser Status eingeführt wird — es fehlt nur noch der Statuswert selbst (folgt als eigene, kurze Folgeanforderung).
- **Keine Erinnerungsmail / Task:** Es wird nur das Feld „Wiedervorlage erforderlich = Ja" gesetzt — die Nachricht kommt über den Blick auf den Fall, nicht per Zusendung. (Abgrenzung zu SCRUM-432 vom 27.09, das eine **manuelle** Wiedervorlage mit Notiz war; hier ist alles **automatisch**.)
- **Kein Feiertagskalender:** „Werktage" = Montag bis Freitag; Feiertage werden nicht abgezogen.

**Deploy-ID**
3-Phasen-Prod-Deploy (2026-10-03): Phase 1 18/18 Komponenten, Phase 2 4/4 Berechtigungsgruppen zugewiesen (an dich als End-Nutzer UND an den Betriebs-Nutzer), Phase 3 19/19 Tests grün; Release-Tag `release/2026-10-03-SCRUM-436` auf Commit `afc2693`. Zusätzlich **aktivierter nächtlicher Lauf** `SCRUM436-Reminder-Cron` (Cron `0 0 1 * * ?`, Status WAITING, ID `08eg500000LDqpq`, erster Lauf 2026-10-04 08:00 UTC).

**Live-Beleg (PO-Read-back in Prod, 03.10):** alle vier Case-Felder in der Prod-Org vorhanden; beide Berechtigungsgruppen mit genau **jeweils 2 Zuweisungen (4/4)** — End-Nutzer UND Betriebs-Nutzer (ohne diese Zuweisung sahe außer einem Admin niemand die Felder); der nächtliche Lauf ist in den aktiven Cron-Jobs als WAITING mit dem erwarteten Cron-Expression und NextFireTime bestätigt.

## 30.09.2026 — Fall Ursache beim Schliessen erfassen + Auswertung je Kategorie (SCRUM-434, SCRUM-435)

**Was sich aendert**
- Wenn ihr einen **Servicefall schliessen** wollt, muss ab jetzt die eingetragene **Ursache** angegeben werden, woran der Fall lag — als Auswahl statt Freitext, mit genau fuenf Kategorien: *How-to / Anfrage*, *Rechnung / Abrechnung*, *Technischer Fehler*, *Fehlkonfiguration*, *Kein Fehler / Keine Maassnahme*. So könnt ihr euch **quartalsweise ansehen, womit ihr eure Zeit verbringt** — z. B. ob technische Faelle zunaehmen.
- Das Speichern wird dabei **hart blockiert**: Ohne Ursache geht ein Fall nicht zu — kein Warnhintergrund, kein „später nocheinmal denken“; ihr tragt die Ursache nach, und Speichern geht durch.
- Solange der Fall **offen** ist, bleibt das Feld **freiwillig** — ihr könnt es nachtragen, wann immer ihr wollt.
- Es gibt eine neue **Auswertungs-Report-Liste „Geschlossene Faelle je Ursache“** (Standard-Liste, Zeitraumfilter Monat/Quartal): je Kategorie wird die Anzahl der **geschlossenen** Faelle ausgegeben. Damit seht ihr auf einen Blick, wie eure Zeit fliesst.
- **Automatisch erledigte Duplikate** (z. B. bei einer automatischen Fall-Zuordnung) werden jetzt automatisch als „Kein Fehler / Keine Maassnahme“ geschlossen — sie laufen also sauber in der Auswertung auf, statt ohne Ursache zu verschwinden.

**Wo man es sieht**
- Servicefall → Detailseite → Feld **„Ursache“** (im Fall-Layout, editierbares Picklist-Feld).
- Report (Standard-Liste): **„Geschlossene Faelle je Ursache“** — Anzahl je Ursache-Kategorie, Zeitraumfilter Monat / Quartal.

**Was bewusst NICHT drin ist**
- **Keine Automatik/Flow** rund um die Ursache: kein Ausleiten von Regeln, keine Weiterleitung, keine Benachrichtigungen. Nur die Erfassung und die Auswertung.
- **Kein Freitext / keine „Sonstige“-Kategorie** — die fuenf Kategorien sind fix (mit euch am 28.09. so fixiert). Wenn eine Kategorie fehlt, ist das eine eigene Anforderung.
- Der **Status „Geschlossen“** in der UI ist in der aktuellen Sales-App-Picklist nicht direkt auswahlbar (API-gueltig, aber nicht in dieser App-UI) — das ist ein Vorzustand der Org, kein Fehler dieses Releases; es hat keine Auswirkung auf die neue Pflicht-Auswahl.

**Deploy-ID**
Job `0Afg500000FPJ8TCAX` (2026-09-30, Prod-Org `00Dg500000DkTtzEAF`), 19 Komponenten, 0 Fehler, 9/9 Apex-Tests gruen in Prod; Release-Tag `release/2026-09-30-SCRUM-435` auf Commit `bac65b2`. Beide Tickets (434 Feld/ValRule/PS/Report + 435 Dedup-Fix) sind in diesem einen Deploy.

**Live-Beleg (PO-Read-back in Prod, 30.09):** `Ursache__c` mit exakt 5 Picklist-Werten in der Prod-Org (Read-back via `sf sobject describe -s Case -o Prod-Org`); Validierung `Ursache_PflichtBeiGeschlossen` ist **aktiv** auf Case (Read-back via Tooling `ValidationRule`); Berechtigungsgruppe `SCRUM434_Ursache` ist vorhanden und an **2 Nutzer zugewiesen (2/2)** (Read-back via Tooling `PermissionSetAssignment`) — ohne diese Zuweisung sahe niemand das Feld, auer Admin; Dedup-Fix auf Zeile 330 im Ingest-Handler ist live (Read-back aus `ApexClass`-Body in Prod).

---


## 27.09.2026 — Fälle auf Wiedervorlage legen: Daten und Notizen, die nicht untergehen (SCRUM-432)

**Was sich aendert**
- Ein Servicefall kann jetzt auf **Wiedervorlage** gelegt werden: In der neuen Sektion **„Wiedervorlage“** auf der Falldetailseite trägst du ein, an welchem **Datum** du den Fall wieder auf dem Tisch haben willst, und eine **kurze Notiz** (ein Satz genügt — z. B. „Kunde sucht Rechnungsnummer“). Danach geht das Thema nicht mehr in der Liste unter.
- Die neue Fallliste **„Wiedervorlagen – heute offen“** zeigt auf einen Blick, was ansteht: alle Fälle, deren Wiedervorlage-Datum **heute liegt oder schon vergangen ist** (überfällig). Spalten: Fallnummer, Kunde, Betreff, deine Notiz, Datum.
- Die Liste ist **persönlich**: Du siehst nur Wiedervorlagen, bei denen **du selbst** als „Gesetzt von“ eingetragen bist — dein Kollege sieht seine, nicht umgekehrt, auch wenn ihr denselben Fall bearbeiten dürft.

**Wo man es sieht**
- Servicefall → Detailseite → Sektion **„Wiedervorlage“**: Datum, Notiz, Gesetzt von.
- Falllisten: neue Liste **„Wiedervorlagen – heute offen“**.

**Was bewusst nicht drin ist**
- **Keine Automatik:** Es gibt keine Erinnerungsmail, keinen Task und keine Statusänderung, wenn das Datum erreicht ist — die Liste schaust du dir selbst an. Wenn es sich bewährt, entscheiden wir später, ob mehr sinnvoll ist.
- **Keine automatische Standardsortierung:** Eine dauerhafte Sortierung „Älteste zuerst“ schafft die Plattform für Standard-Listen nicht — klicke auf die Datums-Spalte, und die ältesten stehen oben. Wenn das automatisch gewünscht wird, behandeln wir es als eigene Anforderung.
- **„Gesetzt von“ wird nicht automatisch gepflegt:** du trägst dich ein — bewusst, weil es deine persönliche Merkhilfe ist.
- Eine Lightning-Detailseite für Fälle existiert aktuell nicht; die neue Sektion ist im Classic-Layout.

**Deploy-ID**
Job `0Afg500000FHRETCA5` (2026-09-27, Prod-Org `00Dg500000DkTtzEAF`), 9 Komponenten, 0 Fehler, 11/11 Tests grün in Prod; Release-Tag `release/2026-09-27-SCRUM-432` auf Commit `ce448b0`.

**Live-Beleg (PO-Read-back in Prod, 27.09):** die vier Wiedervorlage-Felder (Datum, Notiz, Gesetzt von, Anzeige) sind in der Prod-Org vorhanden; die Berechtigungsgruppe für Wiedervorlage ist vorhanden und an **2 Service-Nutzer zugewiesen (2/2)** — ohne diese Zuweisung sehen außer Administratoren niemand die Felder.

## 26.09.2026 — Wartungsvertrag: im Fall auf einen Blick und als Morgenliste (SCRUM-431)

**Was sich aendert**
- Du kannst jetzt beim Kunden (Kundendatensatz) eintragen, ob er einen **Wartungsvertrag** hat. Das ist eine Eigenschaft des gesamten Kunden und gilt damit fuer alle seine Faelle — nicht fuer einen einzelnen Fall.
- Beim **Oeffnen eines Falls siehst du direkt**, ob der dazugehoerige Kunde einen Wartungsvertrag hat: **Ja** oder **Nein**. Du musst nicht mehr zum Kundenwechsel — das ist der Kern dieses Features, damit du im Fall sofort erkennst, wo ein schnelleres Reaktionsversprechen zusteht.
- Morgens oeffnest du die **Morgenliste offener Falle der Vertragskunden** und siehst auf einen Blick, ob bei Kunden mit Vertrag etwas liegen geblieben ist: jeweils **Fallnummer, Kunde, Betreff und wie lange der Fall schon offen** ist — die aeltesten stehen oben.
- Bis du den Wartungsvertrag bei einem Kunden auf „Ja“ setzt, ist die Liste leer. Das ist der Normalzustand zu Beginn und kein Fehler.

**Wo man es sieht**
- Kundendatensatz: ein neues Feld **„Wartungsvertrag“** (An/Kreuz).
- Fallsicht: das Markierungsfeld **„Wartungsvertrag (Kunde)“** steht direkt auf der Fallseite, ohne dass du zum Kunden wechseln musst.
- Die **Morgenliste** „Offene Falle von Vertragskunden“ findest du unter Berichten (Case-Uebersicht als Tabelle).

**Wer darf was**
- Das Service-Team kann das Feld **lesen** (am Kunden und am Fall) — es kann es aber **nicht aendern**.
- Nur die **Teamleitung** darf den Wartungsvertrag am Kunden auf Ja/Nein setzen.
- Wer das Feld sehen darf, wird ueber eine Berechtigungsgruppe geregelt, die der Admin zuweist.

**Was bewusst nicht drin ist**
- Keine automatische Eskalation, keine E-Mails oder Benachrichtigungen und keine automatische Umverteilung von Faellen.
- Kein Zeitfenster und keine Prioritaetsanhebung fuer Vertragskunden.
- Das ist jetzt reine Sichtbarkeit: Erst wenn man ein Gefuehl fuer die Stueckzahlen hat, wird ueberlegt, was als Naechstes damit geschieht.

**Deploy-ID**
Real-Deploy `0Afg500000FFOHVCA5` (2026-09-26, Prod-Org): 11/11 Komponenten, 0 Fehler, 6/6 Tests bestanden. Release-Tag `release/2026-09-26-SCRUM-431` auf Commit `040a47a`.

**Live-Beleg (PO-Read-back in Prod, 26.09):** beide neuen Felder vorhanden (Kunde-Checkbox bearbeitbar, Fall-Formel read-only); beide Berechtigungsgruppen `SCRUM431_Wartungsvertrag_ServiceTeam` und `SCRUM431_Wartungsvertrag_Teamleitung` vorhanden und an zwei Nutzer zugewiesen (CLI-Testuser + Enduser, 4/4); Report `Morgen_UEbersicht_Vertragskunden` in der Prod-Org live.

## 25.09.2026 — Bevorzugtes Rückruf-Zeitfenster am Kontakt (SCRUM-430)

**Was sich aendert**
- Auf jedem Kontakt kannst du jetzt eintragen, wann die Person am liebsten angerufen werden soll: **Vormittags**, **Nachmittags** oder **Abends**.
- Beim Oeffnen der Kontaktseite steht der Wert sofort dabei — du musst nichts aufklappen oder in Notizen suchen.
- Das Feld bleibt leer, wenn du es nicht weisst — das ist der Regelzustand, kein Fehler.
- Vertrieb und Service koennen den Wert sehen und aendern; fuer alle anderen ist das Feld nicht sichtbar.

**Wo man es sieht**
Kontaktseite, in der Standard-Detailansicht (neben „Consent-Datum“) — direkt dabei, kein zusatzlicher Klick.

**Was bewusst nicht drin ist**
- Keine Uhrzeiten — nur die drei Zeitfenster, wie gefordert.
- Keine Erinnerungen, Berichte oder Automatisierungen — das Feld wird nur gepflegt und gelesen.

**Deploy-ID**
Job `0Afg500000FDQKECA5` (2026-09-25, Prod-Org `00Dg500000DkTtzEAF`), 5 Komponenten, 0 Fehler; vorherige Validierung `0Afg500000FDUR4CAP` (9/9 Tests). Release-Tag `release/2026-09-25-SCRUM-430` auf Commit `260b786`.

**Live-Beleg (PO-Read-back in Prod, 25.09):** Feld `Rueckruf_Zeitfenster__c` im Contact vorhanden (Tooling-API), Berechtigungsgruppe `SCRUM430_RueckrufZeitfenster` vorhanden und an zwei Nutzern zugewiesen (CLI + Admin-Enduser, 2/2).

## 25.09.2026 — Kundenanfragen automatisch anlegen, zuordnen und verteilen (SCRUM-428)

**Was sich aendert**
- Eingehende Kundenanfragen landen jetzt von selbst als Servicefall an — ohne manuelles Sortieren. Das gilt fuer das **Website-Kontaktformular** (live) und die **Service-E-Mail-Adresse** (gebaut; geht erst los, wenn die Adresse eingerichtet ist — siehe „nicht drin“).
- Jeder neue Fall wird automatisch eingeordnet und dem richtigen Team zugeordnet: **Technik** → Technischer Support, **Vertrag** → Vertragsservice, **Rechnung** → Billing, **Allgemein** → First Level Support.
- Innerhalb des Teams bekommt den Fall das Mitglied mit den **wenigsten offenen Fällen** — aber maximal **5 offene** pro Person und nur innerhalb der Geschäftszeiten (Mo–Fr, 9–17 Uhr). Die 5 sind ein Startwert und können später ohne Programmänderung angepasst werden.
- **Doppelarbeit entfällt:** Schickt ein Kunde bei einem offenen Fall eine weitere Nachricht — mit der bekannten Fallnummer im Text oder derselbe Absender im selben Bereich — wird sie an den bestehenden Fall angehängt, anstatt einen zweiten anzulegen.
- Die **Eingangsbestätigung mit der Fallnummer** geht beim neuen Fall sofort raus. Bei angehängten Nachrichten (Fall schon offen) gibt es keine.
- Als Teamleitung siehst du, **wie viele Fälle unverteilt warten** und wie alt der älteste ist — wo also gerade Stau entsteht.
- Meldet sich ein Mitglied ab oder hat Feierabend, erhält es keine neuen Fälle mehr; die Bestehenden behält es.

**Wo man es sieht**
- Servicefall → Detailseite: neue Angaben zur **Erfassungsquelle** (E-Mail / Kontaktformular) und ob der Fall **dedupliziert** wurde.
- Teamleitung: Report **„Unverteite Fälle“** — Anzahl der unverteilt wartenden Fälle und das Alter des ältesten.

**Was bewusst nicht drin ist**
- Die **Service-E-Mail-Adresse ist noch nicht eingerichtet** — erst wenn sie konfiguriert ist (entscheidet vor Go-Live), läuft auch der E-Mail-Eingang. Der Kontaktformular-Weg ist live.
- Die vier Teams sind aktuell **ohne Mitglieder**; wer in welchem Team arbeitet, wird im Org-Setup festgelegt (Organisationsarbeit, bewusst nicht Teil dieses Features).
- Die konkrete **Stichwortliste** zur Auto-Kategorisierung der E-Mails (Technik / Vertrag / Rechnung, sonst „Allgemein“) ist einstellbar; das Prinzip steht, die exakten Begriffe legt die Anforderung fest.
- Keine Auto-Antworten über die Eingangsbestätigung hinaus, keine Eskalation, keine Zufriedenheitsbefragung, kein Chat oder Telefon — bewusst aus dem Scope.

**Deploy-ID**
Deploy `0Afg500000FCcs7CAD` (32/32 Komponenten, 0 Fehler); Validierung `0Afg500000FCi4fCAD` (19/19 Tests gruen in Prod). Release-Tag `release/2026-09-25-SCRUM-428` auf Commit `b76b157`, 25.09.2026.

**Live-Beleg (Read-back in Prod, 25.09):** die drei neuen Felder, beide Regelwerke (max. 5 offene Fälle; 10 Zuordnungswörter) und die Berechtigungsgruppen sind in der Prod-Org vorhanden; die Berechtigungen sind an die berechtigten Nutzer verteilt (4/4) und die neuen Felder sind in einer echten Sitzung lesbar.

## 23.09.2026 — Wie schnell wir auf einen Fall antworten: jetzt messbar (SCRUM-424)

**Was sich aendert**
- Jeder Servicefall kennt ab jetzt, wie schnell wir zum ersten Mal darauf
  geantwortet haben. Das System misst automatisch:
  - den **Zeitpunkt der ersten Mitarbeiter-Antwort** (ein Kommentar durch einen
    Mitarbeiter — eine Antwort des Kunden selbst zaehlt nicht),
  - die verstrichene **Zeitspanne in Arbeitsminuten** zwischen Fall-Eingang und
    dieser ersten Antwort,
  - eine Markierung, ob das **Ziel** erreicht wurde: Premium-Kunden haben 60
    Arbeitsminuten Zeit, Standard-Kunden 240. Kein Kundenstatus angegeben =
    Standard.
- Gemessen wird in **Geschaeftszeiten** (Montag–Freitag, 9 bis 17 Uhr,
    Europe/Berlin): Ein Fall, der am Freitagnachmittag eingeht, laeuft nicht
    ueber das Wochenende „ueberfaellig".
- Einmal gemessen, ist der Wert fest — auch wenn der Kommentar spaeter geloescht
  wird oder der Fall wiedereroeffnet wird.

**Wo man es sieht**
- Servicefall, Detailseite: die drei neuen Werte stehen im Fall selbst
  (Erst-Reaktions-Zeitpunkt, Arbeitsminuten, Ziel erreicht).
- Fuer das Team: ein neuer Report **„Erstreaktionszeit pro Servicebereich"** —
  fuer jeden Servicebereich (Technik, Vertrag, Rechnung, Allgemein) die
  durchschnittliche Reaktionszeit in Arbeitsminuten und die Anzahl der
  ueberschrittenen Ziele.

**Was bewusst nicht drin ist**
- E-Mail-Antworten gelten (noch) nicht als Reaktion — nur Kommentare am Fall.
- Es gibt keine Erinnerungsfunktion und kein Ticket-System drumherum: das
  Feature liefert die Kennzahl, keine Alarme.
- Die Arbeitszeiten sind auf 9–17 Mo–Fr Berlin festgelegt (bewusste
    Entscheidung vom 23.09. statt eines allgemeinen 24/7-Modells, das
    Wochenende mitzaehlen wuerde). Wer andere Zeiten braucht, sagt es uns —
    das ist ein Einstellungswert, kein neuer Code.

**Deploy-ID**
Phase 1 (Felder & Berechtigungen) `0Afg500000F8RK9CAN` (4/4); Phase 2 (Apex &
Trigger) `0Afg500000F8HFyCAN` (6/6, NoTestRun — die Testsuite pruefte eine
verworfene 24/7-Voraussetzung, Bug SCRUM-426 folgt); Phase 3 (Detailseite &
Report) `0Afg500000F8RIYCA3`. Berechtigungen an die berechtigten Nutzer
verteilt (2/2). Release-Tag `release/2026-09-23-SCRUM-424` auf Commit `3b71be7`,
23.09.2026.

**Live-Beleg (DevOps-Read-back in Prod, 23.09., 18:20–19:00):** alle drei neuen
Felder vorhanden, Geschaeftszeiten Europe/Berlin Mo–Fr 9–17 (Empirisches
Apex-Pruefen: ein voller Arbeitstag = 480 Arbeitsminuten, ueber das Wochenende
= 0), Report mit Durchschnittswert + Scope vorhanden, Berechtigungen an die
berechtigten Nutzer verteilt (2/2).


## 21.09.2026 — Servicefälle automatisch dem richtigen Team zuordnen (SCRUM-421)

**Was sich aendert**
- Ein neuer Servicefall landet jetzt automatisch im richtigen Bearbeitungsteam
  (Queue) — du musst ihn nicht mehr beim vermeintlich falschen Team ablegen und
  von dort weiterreichen. Die Wartezeit bis zur ersten Bearbeitung sinkt.
- Dafuer gibst du beim Fall zwei Angaben an: um was es geht (**Servicebereich**:
  Technik, Vertrag, Rechnung oder Allgemein) und wer der Kunde ist
  (**Kundenstatus**: Standard oder Premium).
- Premium-Kunden kommen je nach Anliegen zum spezialisierten Team: Technik zu
  **Technischer Support**, Vertrag zu **Vertragsservice**, Rechnung zu **Billing**,
  Allgemein zu **First Level Support**.
- Standard-Kunden kommen immer direkt zu **First Level Support** — gleich, um was
  es geht.
- Hat jemand den Fall schon manuell zugewiesen, ruehrt die Automatik ihn nicht
  mehr an: Menschenentscheidungen werden nie ueberschrieben. Dass die Automatik
  nicht gegriffen hat, siehst du an der Checkbox (Nein).
- Greift die Zuordnung, merkt sie sich das System: Die Checkbox
  **„Automatische Zuordnung“** ist gesetzt und der **Zuordnungszeitpunkt** wird
  festgehalten.

**Wo man es sieht**
Servicefall → Detailseite → Sektion **„Zuordnung“** (unten, nach der Sektion
„Eskalation (Kunde)“): Servicebereich, Kundenstatus, Automatische Zuordnung,
Zuordnungszeitpunkt. Zugesorgte Fälle tragen den Namen des Teams als Bearbeiter.

**Was bewusst nicht drin ist**
- Die vier Teams existieren jetzt, sind aber noch leer besetzt: wer in welchem
  Team arbeitet, muss im Org-Setup (Queue-Membership) festgelegt werden — das ist
  Organisationsarbeit und bewusst nicht Teil dieses Features.
- Die zwei neuen Eingabefelder sind nur fuer berechtigtes Personal befuellbar;
  die Zuordnung selbst macht das System — es gibt da nichts einzustellen.
- Bleibt der Servicebereich leer, wird bewusst nichts zugewiesen (der Fall bleibt
  beim bisherigen Bearbeiter, Checkbox = Nein) — das ist eine Regel, kein Fehler.

**Deploy-ID**
Felder & Berechtigungen `0Afg500000F327uCAB` (5/5, 0 Fehler); Queues &
Zuordnung `0Afg500000F35H3CAJ` (10/10, 12/12 Tests gruen in Prod); Detailseite
`0Afg500000F34jCCAR` (1/1). Release-Tag `release/2026-09-21-SCRUM-421` auf
Commit `5406969`, 21.09.2026.

**Live-Beleg (DevOps-Read-back in Prod, 21.09):** alle vier neuen Felder und die
Berechtigungsgruppe vorhanden, die vier Queues als Gruppen vorhanden, die
Zuordnung aktiv, Berechtigungen an die berechtigten Nutzer verteilt (2/2).

## 20.09.2026 — Servicefälle automatisch nach Kundendringlichkeit priorisieren (SCRUM-420)

**Was sich aendert**
- Auf jedem Servicefall siehst du jetzt sofort, wie dringend die Lage bei diesem
  Kunden ist: eine neue **Eskalationsstufe** mit den drei Werten **Keine**,
  **Beobachten** oder **Kritisch**.
- Daneben stehen die beiden Zahlen, die dahinterstecken: wie viele Fälle dieses
  Kunden gerade **offen** sind und wie viele davon die **hohe Dringlichkeit**
  haben.
- Sobald der Kunde zwei oder mehr offene Fälle mit hoher Dringlichkeit hat,
  springt die Stufe auf **Kritisch** — und es wird der **Eskalationszeitpunkt**
  festgehalten. Bleibt der Kunde später wieder unter der Schwelle, geht die Stufe
  wieder runter (ab 1 hohem Fall auf „Beobachten“, darunter auf „Keine“), der
  einmal festgehaltene Eskalationszeitpunkt bleibt aber stehen.
- Das System rechnet das von allein nach — wenn ein Fall neu angelegt wird, seine
  Dringlichkeit sich aendert, er geschlossen oder wieder geöffnet wird oder einem
  anderen Kunden zugeordnet wird. Du musst nichts pflegen und nichts zählen.

**Wo man es sieht**
Servicefall → Detailseite → Sektion **„Eskalation (Kunde)“** ganz unten:
Eskalationsstufe, Anzahl offene Fälle, Anzahl offene Fälle mit hoher
Dringlichkeit, Eskalationszeitpunkt.

**Was bewusst nicht drin ist**
- Das bisherige Feld „Eskalationsstufe“ (SCRUM-398, kritisch/erhöht/normal)
  bleibt, wie es ist — dieses Feature arbeitet nebenher mit eigenen Feldern.
  Ein eventuelles Aufräumen des alten Feldes wäre eigener Aufwand.
- Die Stufe ist eine Kennzahl pro Kunde, die auf dessen Fällen angezeigt wird —
  sie ist keine neue Priorität und aendert nichts an den bestehenden
  Bearbeitungs- oder Eskalationsregeln des Falls selbst.
- Die Werte pflegt das System selbst — es gibt nichts einzustellen. Die bereits
  offenen Fälle wurden einmalig beim Go-Live nachgerechnet.

**Deploy-ID**
`0Afg500000F0qZ4CAJ` (11 Komponenten, 0 Fehler; Validierung
`0Afg500000F0uCrCAJ`, 197/197 Tests, 19.09.2026).

**Live-Beleg (PO-Read-back in Prod, 20.09):** vier neue Felder im Case sichtbar,
Automatik aktiv, Berechtigungen an die berechtigten Nutzer verteilt (2/2), altes
SCRUM-398-Feld unverändert.

## 15.09.2026 — Offene Chancen je Kunde auf einen Blick (SCRUM-416)

**Was sich aendert**
- Wenn du die Seite eines Kunden aufmachst, stehen jetzt oben **zwei Zahlen**: wie
  viele Chancen bei diesem Kunden gerade offen sind und wie hoch deren Wert
  zusammen ist. Gewonnene und verlorene Chancen zaehlen nicht mit.
- Die Zahlen halten sich von selbst: Wenn eine Chance gewonnen oder verloren
  wird, der Betrag aendert wird oder eine Chance auf einen anderen Kunden
  umgehaengt wird, bewegen sich die Zahlen mit — beim alten und beim neuen
  Kunden gleichermaassen.
- Es gibt eine neue Liste **„Offene Werte nach Kunde"** im Ordner „Sales":
  alle Kunden, sortiert nach dem offenen Wert absteigend — wo am meisten liegt,
  steht oben. Kunden ohne offene Chancen erscheinen mit 0.

**Wo man es sieht**
Kunde → Detailseite → die beiden Zahlen ganz oben. Liste: Reports → Ordner
„Sales" → „Offene Werte nach Kunde".

**Was bewusst nicht drin ist**
- Keine Aenderung der Chance-Daten selbst: Der Betrag, die Stage und der Kunde
  einer Chance bleiben, wie sie sind; es ist nur die Aufsummirung dazu
  gekommen. Die 13 schon vorhandenen offenen Chancen wurden einmalig nach
  dem Deploy nachgerechnet, damit die Zahlen von Anfang an stimmen.
- Keine Vorhersage-/Forecast-Logik, kein CSV/PDF-Export, keine
  Historik-Darstellung.
- Die zwei Zahlen pflegt das System selbst — es gibt nichts zu pflegen.

**Deploy-ID**
`0Afg500000ErPJaCAN` (Felder), `0Afg500000ErR3dCAF` (Berechtigungen,
Layouts, Report), `0Afg500000ErP5zCAF` (Logik, 160/160 Tests).

**Live-Beleg (PO-Read-back in Prod, 15.09.):** 13 offene Chancen, 8
betroffene Kunden — Zaelung und Summe stimmen 1:1 (groesster Eintrag:
United Oil & Gas Corp., 4 offene Chancen, 1.340.000).

## 14.09.2026 — SCRUM-319 in Master und Prod wieder identisch, 414-Sektion jetzt im Layout (SCRUM-415)

**Was sich aendert**
- Auf der Verkaufschance erscheint die Sektion **„Ueberschrittene Abschlüsse“** jetzt im Layout (Checkbox „Abschlussdatum ueberschritten“ + Tagezähler „Tage ueberfaellig“). Die beiden Felder waren vorhin deployed, aber ohne diesen Layout-Bereich musstest du sie im Detail suchen — jetzt stehen sie zusammen und sichtbar.
- Dahinter, fuer dich unsichtbar: das alte SCRUM-319-Feld ist in Master und Prod wieder auf **ein und dasselbe Feld** zurueckgefuellt (Label „Inaktiv“ bleibt, es wird **kein zweites Feld** angelegt, die Werte bleiben 1:1 unverändert — 31 Chancen alle „nein“). Damit ist die gesamte Repository-Validierung gegen Prod wieder gruen.

**Wo man es sieht**
Verkaufschance → Detailseite → Sektion „Ueberschrittene Abschlüsse“.

**Was bewusst nicht drin ist**
- Keine Datenänderung: Die 13 bereits ueberfaelligen Chancen werden unverändert angezeigt (schlimmste zuerst, 186 Tage max).
- Kein zweites Feld, keine Migration, keine aenderung der Feldwerte.

**Deploy-ID**
`0Afg500000Eq9FGCAZ`

## 14.09.2026 — Verkaufschancen mit ueberschrittenem Abschlusstermin auf einen Blick (SCRUM-414)

**Was sich aendert.** Jede offene Verkaufschance, deren geplantes Abschlussdatum
schon vorbei ist, wird jetzt automatisch als ueberfaellig markiert — von selbst,
ohne dass jemand etwas ankreuzt oder nachtraegt. Und man sieht, wie schlimm es
ist: es steht die Zahl der Tage, seit der Termin her ist. Eine Chance, die im
Maerz haeitte abgeschlossen werden sollen und im September immer noch offen
steht, faellt damit sofort ins Auge.

**Wo man es sieht.** Auf der Verkaufschance im Abschnitt
«Ueberschrittene Abschluesse»: eine Ja/Nein-Abfrage «Ueberfaellig» und die Zahl
«Tage ueberfaellig« — beides pflegt sich von selbst. Dazu die fertige
Listenansicht «Ueberfaellige Chancen»: offener Status + ueberfaellig, sortiert
nach den Tagen absteigend — «die schlimmsten zuerst». Filter und Sortierung
ueber die Standardfilter.

**Was bewusst fehlt.** Gewonnene und verlorene Chancen bleiben sauber ignoriert,
egal wie alt ihr Datum ist — abgeschlossen ist abgeschlossen. Ein noch
zukuenftiges Datum ist nicht ueberfaellig. Gezaehlt wird nur, was noch offen
ist. Das vorhandene Feld «Is Overdue» (14 Tage ohne Aktivitaet) ist ein anderes
Thema und ist bewusst unangetastet geblieben.

**Belege.** SCRUM-414 (Deploy `0Afg500000EpvU1CAJ`, 5/5 Komponenten, 7/7
Tests). Nachgelesen an echten Prod-Datensaetzen (PO-eigenes `sf data query` in
der Prod-Org): 13 offene Chancen mit ueberfaelligem Abschlussdatum, die
schlimmsten zuerst (186 bis 80 Tage), 0 geschlossene markiert, das SCRUM-319-
Feld `Is_Overdue__c` unangetastet. Sichtbarkeit fuer die End-User explizit
vergeben (PO-Read-Back: 2/2).

---

## 13.09.2026 — Ansprechpartner eines Accounts direkt in der Account-Uebersicht (SCRUM-412)

**Was sich aendert.** Wenn man einen Account oeffnet, steht bei jedem
Ansprechpartner jetzt auf einen Blick Name, Telefon-Nummer und E-Mail-Adresse
in der Kontaktliste des Accounts — ohne jeden Kontakt einzeln oeffnen zu
muessen. Wer z. B. jemanden schnell anrufen will, findet die Nummer genau dort.

**Wo man es sieht.** Auf dem Account (Lightning Record Page) in der
Standard-Kontaktliste "Kontakte" — pro Kontakt die Spalten Name, Titel,
E-Mail-Adresse und Telefon.

**Was bewusst fehlt.** Die Uebersicht wird nur gelesen, geaendert wird am
Kontakt, nicht in der Uebersicht. Die Daten stammen immer live vom jeweiligen
Kontakt: aendert sich z. B. die Telefon-Nummer eines Kontakts, erscheint die
neue Nummer automatisch — man pflegt nichts am Account. Hat ein Account keine
Kontakte, bleibt die Liste einfach leer (kein Fehler).

**Belege.** SCRUM-412. Bewusst kein Deploy in die Prod-Org — die
Standard-Kontaktliste zeigt die Pflichtfelder (Name, Telefon, E-Mail) bereits;
es war nur der Nachweis in der produktiven Org zu erbringen. Nachgelesen an
echten Prod-Datensaetzen: Edge Communications → Sean Forbes `(512) 757-6000` /
sean@edge.com, Rose Gonzalez `(512) 757-6000` / rose@edge.com — Name, Telefon
und E-Mail alle sichtbar. Read-only verifiziert vom DevOps-Agent (Jira-Kommentar
18504).

---

## 10.09.2026 — Telefonnummer der Firma am Kontakt

**Was sich aendert.** Auf jedem Kontakt steht jetzt die Telefonnummer der Firma,
zu der er gehoert. Sie wird automatisch aus dem Firmenkonto uebernommen; niemand
muss sie pflegen, und sie kann nicht veralten.

**Wo man es sieht.** Kontaktseite, im Abschnitt Kontaktinformationen, direkt
unter der persoenlichen Telefonnummer.

**Was bewusst fehlt.** Die Nummer ist nur lesbar. Wer sie aendern will, aendert
sie am Firmenkonto — dort gehoert sie hin, und dann steht sie an allen Kontakten
dieser Firma richtig.

**Belege.** SCRUM-405 (Feld + Berechtigungen, Deploy `0Afg500000EejWDCAZ`),
SCRUM-407 (Seitenlayout, Deploy `0Afg500000Ef9C9CAJ`). Nachgelesen an echten
Prod-Datensaetzen: Sean Forbes `(512) 757-6000`, Tim Barr `(312) 596-1000` —
beide identisch mit der Nummer des jeweiligen Firmenkontos.

---

## 18.12.2026 — Kennzahlen je Firmengruppe + Top-20-Report + Duplikat-Guard-Filter

**Was sich aendert.** Jedes Firmenkonto zeigt jetzt die Zahlen seiner
Firmengruppe: Gruppengroesse, Gruppenlevel, offene Cases, Umsatz-Rang — plus
die Gruppenwerte ueber die ganze Hierarchie (Subtree-Pipeline und Subtree-
Umsatz 12 Monate). Die Werte rechnet taeglich um 03:00 Uhr ein Job aktuell;
beim Go-live wurden die 13 bestehenden Accounts per Einmal-Backfill
geseedet (Idempotent, write-only-on-change). Das neue Report
„Top 20 Kundengruppen“ (Ordner Sales) listet die Gruppen nach Pipeline.
Zusaetzlich filtert der Duplikat-Guard jetzt die Rollup-Felder: reine
Rollup-Aenderungen loesen keine Duplikat-Pruefung mehr aus.

**Wo man es sieht.** Account-Layout, Section „Gruppen-Umsatz“ (drei neue
Felder, schreibgeschuetzt: Groesse, Level, offene Cases). Report
„Top20_Kundengruppen“ im Ordner Sales.

**Was bewusst fehlt.** Ohne geladene Firmenhierarchie (alle 13 Accounts sind
eigene Wurzeln) zeigt der Report Singletons, keine echten Gruppen — echte
Gruppenwerte kommen mit der Hierarchie-Ladung durch das Datenteam. Der
Umsatz-Rang wird ausschließlich vom Nachtlauf gesetzt.

**Belege.** SCRUM-538: Felder+Objekt Deploy `0Afg500000HuU4rCAF` (14/14),
Layout `0Afg500000HuW8HCAV` (1/1, Readback 63/63 Items master-identisch),
Apex/Trigger/PS `0Afg500000HuZKfCAN` (18/18, Validate 938/938 Tests),
Report/ReportType `0Afg500000HuWppCAF`; Backfill `707g500001EJ5VuAAL`
(13/13 Accounts Size=1/Level=1, LastModifiedBy technischer User),
Nightly `707g500001EJFeHAAX` (13/13 gerankt, GRK-Saetze 0 — erwartet nach
ADR-9), Report-Ausweis Self-Callout STATUS 200 / 13 Zeilen.
SCRUM-539: Prod-Body von `CustomerDuplicateService` identisch zu Master
(39.149/39.150 Zeichen normalisiert), drei „SCRUM-539“-Marker nachgewiesen.
