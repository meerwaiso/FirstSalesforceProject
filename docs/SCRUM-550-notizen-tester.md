# SCRUM-550 Notizen (Tester)

Hart erkämpfte Befunde — jede Zeile verifiziert, mit Fundstelle.

## Setup / Org-Fakten (gemessen 23.12.2026)
- Default-Org = Test-Org (devops-agent@cline.test), Instance resourceful-bear-6f1u4j-dev-ed.trailblaze.my.salesforce.com (`sf org display`).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-550, Branch feature/SCRUM-550-servicestunden-kontingente, HEAD c585545.
- node_modules im Worktree = Symlink auf Shared-Checkout (package.json-Dependencies identisch, nur prepare-Skript unterscheidet sich — diff gemessen).
- Alle 6 Objekte in Test-Org vorhanden (EntityDefinition-Query): Stundenblock__c, Zeitbuchung__c, Stundenverbrauch__c, Monatsabschluss__c, Feiertag__c, Kontingent_Config__c.
- Report vorhanden: SCRUM550_Monatsreport_Servicestunden (Report-Query DeveloperName LIKE 'SCRUM550%').
- PSA-Readback: 6 Einträge — 3x SCRUM550_{Agent,Teamleitung,Innendienst} je 005WU000017tBhRYAU (meerwais.osmani) + 005WU000017tEKLYA2 (devops-agent).
- Developer-Evidenz (Kommentar 24941): 25/25 Apex grün im Normal-Run (Engine 8, Notify 10, FLS 4, Migration 3); CI Run 51196020286 success auf Head c585545.

## Architect-Test-Scope (Kommentar 24942)
- E2E: AC8 (UI-Feldanzeige Account/Case), Buchungs-Erfassung, Überzug-Sichtbarkeit, Monatsabschluss-Close, AC10-Report-Exaktheit, AC12 Negativ-Zugriff.
- AC9-UU-Kanal: Stichprobe. Org-Steps S4/S5 verifizieren (Report-Tab-Sichtbarkeit, Lightning-Platzierung).
- S1/S3/S7 (Prod) bleiben DevOps/PO.

## Test-Plan (Coverage-Ziel)
- Apex-Regression: SCRUM550KontingentEngineTest + NotifyTest + FlsTest + MigrationTest selbst laufen lassen (RunSpecifiedTests) — AC1/2/3/4/6/7/9/11/12-Logik.
- E2E-Spec tests/e2e/SCRUM-550-kontingent.spec.ts: AC8 Feldanzeige (Details-Tab Account + Case), Buchung via UI -> Block-Rest sinkt (async Queueable -> poll), Überzug-Zeile sichtbar, Monatsabschluss-Close -> Buchung im geschlossenen Monat abgewiesen, AC10-Report-Totale vs SOQL.
- Fixtures: TEST-550-* Namen, Seed via Apex-File (sf apex run --file), Cleanup in Spec/Sweep (Memory: Specs die Org-Records anlegen leaken — Fixture-Namen sweepen und COUNT() nachmessen).
- Recalc ist ASYNC (Queueable) nach UI-Buchung: mind. Warten/pollen bevor Saldo-Änderung assertiert wird (Memory: >= 4 min bei Async-Side-Effects; Queueable i.d.R. schneller — erst pollen, dann eskalieren).

## Befunde
- Seed `scr550-e2e-seed.apex` laeuft: Account 001WU00002Q97NFYAZ (TEST-550-E2E-Kunde), Case 500WU000036Ts6TYAS (00003507, High), Block frueh 5h/+10d (a0gWU000001POMjYAO), Block spaet 40h/+300d (a0gWU000001POMkYAO). RecalcAccount synchron -> Account.Rest=45, Naechstes_Ablauf=2027-01-02. Idempotent (2. Lauf neu=false, Sweep storniert alte Buchungen — Delete-Guard ZeitbuchungTrigger before delete, Ausnahme nur Test.isRunningTest()).
- Anon-Apex: Single-Record-Zuweisung `X = [SELECT ... LIMIT 1]` wirft bei 0 Zeilen (List has no rows) -> immer auf List queryen.
- Objekt-Listviews OHNE Tab erreichbar: /lightning/o/Zeitbuchung__c/list und /lightning/o/Monatsabschluss__c/list rendern mit New-Button (gemessen via _probe550-modal.spec.ts + probe-locators).
- Zeitbuchung-New-Modal (geprobt): input[name="Buchungsdatum__c"], Lookup input[aria-label="Fall"] role=combobox, input[name="Dauer_Stunden__c"] spinbutton; Buttons Save (name=SaveEdit) / Save & New / Cancel. Taetigkeit__c NICHT im Formular.
- Close-Sperre-Message (ZeitbuchungHandler Z107): 'Monat abgeschlossen — Korrekturen buchen in den laufenden Monat.'
- Snapshot-Semantik (MonatsabschlussHandler.snapshot gelesen): Gekauft = Anfangs-Summe der im Monat per CreatedDate angelegten Nicht-Import-Bloecke; Verbraucht/Ueberzug = Zugebuchte_Stunden der Nicht-stornierten Monats-Buchungen (nach Ist_Ueberzug); Verfallen = Rest-Summe der im Monat ablaufenden Bloecke; Rest = Account-Saldo am Close-Tag.
- NotifyJob: Defaults 20%/30d ohne Config-Record (Org hat 0 Config-Records); sendAll ohne Test-Guard -> LIVE-Versand an Account-Owner.
- Report: scope=organization, 0 Filter, baseObject Monatsabschluss__c, Spalten Gekauft/Verbraucht/Verfallen/Ueberzug/Rest + Account.Name + Monat.
- Record-Page-Formate: de-DE (Haus 546 gemessen: "20.12.2026, 13:28", "50.000 €") -> Number-Asserts als "45,00", Datum als tt.mm.jjjj.
- Related List auf Account: Objekt-Label "Monatsabschluss" -> Heading-Regex /Monatsabschluss/ (Prafix-Match, Haus 4b2).
- Läufe 23.12. ~00:40: E2E-Spec (proc_7081e700ec7c) + Apex-Regression 4 Klassen (proc_a62501f23ee2, /tmp/apex-regression-550.json) laufen.
- Fixture-Leak (dokumentiert): Account+Case der Fixtures bleiben dauerhaft stehen (stornierte Buchungen referenzieren das Case, Restrict); Seed sweeppt Buchungen/Blocks/Closings bei jedem Lauf -> Leak ist bounded (1 Account + 1 Case + stornierte Buchungen). Gleiches Muster fuer TEST-550-NOTIFY-Kunde.
- **Apex-Regression (eigener Lauf, 23.12. ~00:41)**: `sf apex run test -t SCRUM550{KontingentEngine,Notify,Fls,Migration}Test` -> outcome **Passed, 25/25, failRate 0%**, testRunId 707WU00001cITIn, 60.6 s, als devops-agent@cline.test. Methodennamen bestaetigt: Engine ac1Ac2_bookingDeductsEarliestBlockFirst / ac3_weekendAndHolidayFactor / ac4_parentBlockOnlyWithPermission / ac5_overrunAndDecisions / ac6_lateCorrectionRestoresBalance / ac7_closedMonthLocksBookings / deleteGuardsBlockUserDeletion / zeroDurationRejected; FlsTest ac12_userWithoutPS_cannotReadNewFields (runAs ohne PS: 5x isAccessible/isUpdateable=false + USER_MODE-Query 0 Zeilen — falsifizierbar, kein Dummy-Assert) + agentPS_editableMatrix.
- **AC9-Spotcheck (eigener Lauf, 00:50)**: `scr550-notify-spotcheck.apex` — Block A (Anfangs 10, 8h gebucht -> Rest 2): RUN1 setzt low=2026-12-23 UND ablauf=2026-12-23 (beide Schwellen, 2 Mails); Import-Block B (Ablauf today+30, IM 30-Tage-Fenster): low/ablauf bleiben **null** (AC11-Sperre ueberstimmt Schwelle); RUN2: Markierungen unveraendert (Einmaligkeit je Block+Schwelle, U2). Keine Limit-WARNung -> Messaging.sendEmail lief live (Empfänger = Account-Owner = CLI-User). Account TEST-550-NOTIFY-Kunde a0gWU000001POhhYAG/POhiYAG.
- **E2E-Lauf 1 (00:40)**: AC8 Account + AC8 Case PASS (6 s / 4 s). T3 (AC1/AC2) rot: 30 s Default-Timeout — Lookup-Suche mit "CaseNumber + Id" fand keine Option (Sonde 550b bewies: nur CaseNumber liefert option "00003507 TEST-550-E2E-Fall"; ein barer option.first()-Klick trifft 'Show more results' und navigiert aus dem Modal). Fix: fill(caseNumber) + filter hasText; test.setTimeout(300000) fuer T3-T5. Buchung wurde NICHT gelandet (Org-Zustand nach Lauf 1: Rest 45, 0 Buchungen) — Seed sweeppt trotzdem bei jedem Lauf.
- CI auf Test-Commits: Run 51199926823 (Head 702f68c) success; fa3ab4e (Timeout/Lookup-Fix) gepusht.
- **E2E-Lauf 2 (00:57, 5.5 min)**: AC8 x2 PASS wieder; T3 rot bei vollem 300 s — Failure-Screenshot zeigt das ADVANCED-SEARCH-MODAL: der Klick `option.filter(hasText: caseNumber).first()` trifft 'Search Show more results for "<nummer>"' (Option steht IM LISTBOX-TEXT VOR dem echten Ergebnis und enthaelt die Fallnummer!) -> Navigation aus dem New-Modal; Radio-Auswahl + Select noetig, Test haengt. Fix (Commit 590fe2d): Matcher `new RegExp(caseNumber + '\\s+TEST-550-E2E-Fall')` — 'Show more' matcht nie das Subject. Buchung erneut NICHT gelandet (0 Buchungen nach Lauf 2).
- **Advanced-Search-Falle gemerkt**: Lightning-Lookup 'Show more results' ist eine EIGENE Option mit dem Suchbegriff im Text — Matcher immer auf Inhalt des echten Ergebnisses verschaerfen (Nummer + Name), nie nur den Suchbegriff.
- **E2E-Lauf 3 (01:03)**: T3 rot sofort (57 s): Regex-Matcher fand keine Option. **Sonde 550c**erklaert warum: `document.querySelectorAll('[role=option]')` = LEER, `getByRole('option')` = 3 Treffer aber `allTextContents()` = `['','','']` — der Option-Text liegt in einer (geschlossenen) Shadow-Root; `hasText`/`textContent` sehen ihn nie, nur der A11y-Baum (ariaSnapshot) zeigt ihn. Zweite Falle: ohne Wartefenster nach `fill()` ist `getByRole('option').count()` = 0 (Ergebnis-Liste rendert zeitversetzt; Sonde hatte 6 s).
- **Fix (Commit, T3-Verifikation gruen 44.9 s)**: Helper `clickLookupOption(page, suchbegriff, zielLabel)`: (1) `getByRole('option').first().waitFor({state:'attached'})`, (2) ariaSnapshot-Zeilen `/^\s*- option /` filtern, Zielzeile = enthaelt Suchbegriff UND Label, (3) `getByRole('option').nth(zielIdx).click()`. Kein Rate-Index, kein Text-Matcher — Index kommt aus demselben A11y-Baum, der den Text zeigt. Gilt fuer T3/T4/T5.
- **Merkregel Shadow-Lookups**: Wenn ein Lightning-Lookup-Ergebnis per textContent/hasText nicht auffindbar ist, aber der ariaSnapshot es zeigt -> Index ueber A11y-Zeilen + nth() klicken. `getByRole` zählt die Elemente, `textContent` ist leer — das ist kein Widerspruch, sondern geschlossener Shadow-Inhalt.