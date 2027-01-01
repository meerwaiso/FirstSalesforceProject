# SCRUM-580 Notizen (Tester)

## finales Ergebnis 01.01.2027 ~02:15 — URTEIL GRUEN (Render-Zeile ehrlich gescoped)

### Live-Evidenz (Test-Org, Fixtur tests/e2e/scr580-e2e-seed-remind.apex + -remind-run.apex)
- Fixtur: Account A (Owner = CLI), Account B (Owner = CLI); Kurs R1 (2 Monate,
  Modell X, Termine T1 heute+5 / T2 heute+20), R3 (4 Monate, T3 heute+6 —
  574-G3: Trainer darf nicht zwei Termine am selben Tag), R4 (1 Monat,
  Modell Z, T4 heute-40); Kontakte R-A..R-H auf A; Bookings: R-A Booked auf
  T2 (Daempfung), R-D Waiting auf T2 (daempft NICHT, Ruling 25265a).
- **AC1 (Headcount + Luecken-Flag + Scoping) — LIVE GRUEN:**
  Controller-Owner-Pfad (CLI = A-Owner): VOR R-H-Wechsel X head=7, Y head=2,
  Z head=0 **gap=true** (R-G abgelaufen); NACH Wechsel (R-H A->B): A X head=6
  (R-H raus), B X head=3 / Y head=2 (C1, D, R-H) — Scoping ueber
  Contact.AccountId folgt dem Firmenwechsel.
- **AC2 (Fenster + einmal pro Person/Kurs) — LIVE GRUEN:** Fenster [heute,
  +3M] inklusiv: R-B/R-D/R-H (VU 2027-03-01) im Fenster; R-C (VU 2027-05-01)
  und R-G (VU 2026-12-22, manuell abgelaufen gesetzt) raus. FeedItem 348->349.
  Idempotenz: zweiter Batch-Lauf -> FeedItem bleibt 349, Marker stabil.
- **AC3 (Refresher-Daempfung) — LIVE GRUEN:** R-A (Booked, Zukunft T2) ->
  KEINE Meldung, Marker false; R-D (Waiting) -> Meldung + Marker true
  (Ruling 25265a: Waiting daempft nicht). FeedItem-Body: Scr580B/D/H drin,
  Scr580A/C/G nicht.
- **AC4 (Empfanger = Account-Owner) — LIVE GRUEN:** FeedItem ParentId = CLI
  (Owner von A UND B); R-H nach Employer-Wechsel trotzdem bei Owner B = CLI
  (aktueller Owner waehrend des Laufs) — "aktueller Kontoeigentuemmer" wörtlich.
- **Marker-Semantik:** gesendete Gruppen True (R-B/R-D/R-H), uebersprungene
  false (R-A/R-C/R-G) — nachtdliche Re-Evaluation bleibt offen.

### Controller-3-Pfade
- **SCRUM580_TesterControllerPathTest 1/1 Pass (100 %)** — selbstentschlt
  (Dev-Form aus testFls_overviewAccess: mkUser/grantPs + ALLE Non-Setup-DML
  inside runAs — sonst MIXED_DML_OPERATION; gemessen). Pfade: Owner OK +
  Zeilen; 575-Viewer OK; fremd ohne PS NO_ACCESS + 0 Zeilen.
- Live-Owner-Pfad gegen Org-Fixtur via remind-run (oben). Teil-FLS-Spalten-
  Gates: Dev-Evidenz testFls_overviewAccess.

### 582-Naht
- Batch-SOQL Z.60: Is_Migrated__c = false (Code gelesen) + Dev
  testSeam_migrated (13/13). LIVE nicht erzeugbar: Is_Migrated user-seitig
  geblockt (578-Befund MIGRATION_SEAM_USER) — ehrlich vermerkt.

### Record-Page-Rendition — RELEASE-ORG-STEP, live nicht testbar
- Probe (tests/e2e/scratch/probe580page.js, House-Auth storageState):
  Account-Seite rendert STANDARD (kein c-account-qualification-overview,
  keine Modell-Namen; Account-Name ja) — **Aktivierung als Org-Default
  fehlt** (Developer 25267 + Architect 25270: Setup-UI-Step wie 504/564).
- FlexiPage IST in der Org: Tooling-Query FlexiPage WHERE DeveloperName LIKE
  '%SCRUM580%' -> 1 Zeile (0M0WU00000Farun0AB). Struktur = Architect-
  Verifikation 25275 (highlightsPanel + detailPanel + Uebersicht + Related
  Lists) + Branch-Datei. Datenpfad = live (Controller).
- CLI-Limit gemessen: `sf project retrieve` fuer FlexiPage/LightningComponent-
  Bundle/Account -> "Nothing retrieved" bzw. "Add the type via PR" — Tool-
  Limitierung, NICHT Beleg fuer Abwesenheit (Tooling-Query alternative).

### Dev-Suite
- 13/13 (Architect-Evidenz 25266/25275, 78/78 Pass-Zeilen, Coverage
  Controller 88 / Batch 96 / Guard 90 / Notifier 94 / Trigger 100 /
  Scheduler 100) — Evidence gilt fort, kein Apex-Delta seitdem.

### GEMESSENE FAKTEN diese Runde (fuer Folgetickets)
- **Valid_From = VERLEIH-Tag (heute), nicht Kurstermin** (gemessen: VU =
  heute + Monate, Monatsanfang) — 578-Notizen-Korrektur noetig? (E1/VU
  2027-12-31 bei Verleih 31.12. passt ebenfalls.)
- **Valid_Until__c ist benutzereditierbar** (Probe: Update auf heute-10
  durchgegangen) — nur Is_Migrated/Expiration_Reminded sind system-
  verwaltet. Gap-Fixtur dadurch moeglich.
- **License-Limit:** Org hat 2 Salesforce-Lizenzen, beide von Admins
  belegt — LICENSE_LIMIT_EXCEEDED bei User-Insert (Persona-Ansatz tot).
  runAs nur im Test-Kontext (TypeException in Anonymous gemessen).
  Existing non-admin: 3x scr527.* (Standard Platform User) + Integration-
  User; fuer runAs-Pfade im Test Kontext nutzbar.
- **MIXED_DML Haus-Pattern (bestaetigt):** Setup-DML (User/PSA) zuerst,
  ALLE Non-Setup-DML inside System.runAs(u) — modelle/mkKurs-Form.
- 574-G3: Trainer darf nicht zwei Course_Date-Termine am selben Tag halten.
- R-H-Wechsel A->B ist ORG-STAND (Scoping-Beweiss); R-G Z-Qual VU =
  2026-12-22 (manuell, Gap-Fixtur); Marker R-B/R-D/R-H = true; FeedItem
  +1 bei CLI (349).

### commits
- 8a3bc49 Fixtur-Skripte (Personas spaeter entfernt), c458cdf Lauf-Skript
  existente User, 1e2ff8b Persona-Skript entfernt, 062fb45 Pfad-Test
  selbstentschlt + Seed-Fix, 60e1268 MIXED_DML-Fix (runAs-Wrapping).