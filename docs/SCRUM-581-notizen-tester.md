# SCRUM-581 Notizen (Tester)

## finales Ergebnis 01.01.2027 ~03:20 — URTEIL GRUEN (Render-Zeile als Release-Step gescoped, wie 580)

### Live-Evidenz (Test-Org, tests/e2e/scr581-e2e-seed.apex + -run.apex)
- Fixtur 2027-02: F1 'TEST-SCRUM581 F1 Kurs' (Price 500, Modell X,
  F-T1 2027-02-10 Cap 10, F-T2 2027-02-20 Cap 4); F-T1: 7 Booked +
  1 Cancelled (Fee 100 nicht erlassen + 50 erlassen), Attendance
  1 No-Show + 1 Passed + 1 Failed; F-T2: 2 Booked + 1 No-Show.
  Kontakte: bestehende Scr578A-D + Scr580A/D/G/H (idempotent).
- **AC1 (Fill Rate) — LIVE GRUEN:** fillByDate F-T1 7/10 = 70.0,
  F-T2 2/4 = 50.0; fillByCourse F1: 9/14 = 64.3 (Rollup). VORHANDENER
  575-Feb-Termin (2027-02-14, 2/2 = 100.0) wird korrekt mitaggregiert.
- **AC2 (No-Show) — LIVE GRUEN:** noShowCount = 2 (exakt die Fixtur-
  No-Shows; Attended=false — GVS hat keinen NoShow-Wert, PO 25279).
- **AC3 (Umsatz-Separation) — LIVE GRUEN:** trainingRevenue 5000.00
  VOLL STAENDIG ERKLAERT: 9x500 (F1) + 2x250 (575-Kurs-Preis, gemessen)
  = 5000 — Controller aggregiert organisationsweit korrekt; feeRevenue
  100.0 (die 50 erlassene Gebuehr raus, Waived__c-Gate).
- **AC4 (Gap-Liste) — LIVE GRUEN:** gapList as of 2027-02-28: genau
  1 Zeile (TEST-SCRUM578 Firma A, TEST-SCRUM580 Modell Z) — R-G-Z-
  Qualifikation vu 2026-12-22 abgelaufen (580-Fixtur), Historien-
  Denominator per Ruling 25265(b). GapRow = accountName + modelName
  — struktureell ohne individuelle PII (25214 wörtlich).
- **AC5 (management-only) — LIVE + TEST:** SCRUM581_TesterAccessTest
  1/1 Pass (ohne PS -> NO_ACCESS; mit PS -> Gate passiert); CLI
  (PS-Inhaber, PSA-Readback 25281) bekommt live status OK.
- **Monats-Wähler/Default:** Controller verlangt 'YYYY-MM' (null ->
  ERROR, Format-Gate gemessen); 2026-12 (letzter abgeschlossener
  Monat, LWC-Formel js Z.7 getMonth()-1) -> status OK, Nullen
  (keine Dez-Fixtur).
- **582-Naht:** Aggregationen SCHLIESSEN migrierte Zeilen EIN (Code
  Doku Z.30 + kein Is_Migrated-Filter in den Aggregaten) + Dev
  testSeam_migrated. LIVE nicht erzeugbar (Is_Migrated user-blocked,
  578-Befund) — ehrlich vermerkt.

### AppPage-Rendition — RELEASE-ORG-STEP (gemessen, wie 580)
- Probe tests/e2e/scratch/probe581tab.js (House-Auth storageState):
  /lightning/n/SCRUM581_Monatsreport laedt (Titel korrekt, Tab-Name
  im Nav), ABER c-monthly-training-report rendert nicht (8s UND 15s
  Warten), kein Error-Panel.
- FlexiPage IST in der Org: Tooling-Query -> 0M0WU00000Fatjh0AB
  SCRUM581_Monatsreport. Branch-Struktur: 3x monthlyTrainingReport-
  Referenz im FlexiPage-File.
- Diagnose: Inhalt-Aktivierung/Platzierung via Setup-UI fehlt —
  EXPLIZIT dokumentierter Release-Step (25283: 'AppPage-Platzierung
  via Setup-UI ist ein Release-Step'; Design-Release-Steps). Daten-
  pfad (Controller) ist live bewiesen — nur die Flaeche wartet.

### Dev-Suite + Evidenz
- 8/8 Pass, Coverage 92 % (Architect 25283: drei 8/8-Laeufe mit
  Job-Ids, letzter NACH Head-Commit; 64 Fail-Zeilen = Iterations-
  Historie vor Fix-Runde). Kein Apex-Delta seitdem — Evidenz gilt fort.

### GEMESSENE FAKTEN diese Runde
- train-Umsatz organisationsweit: Feb 2027 enthaelt auch 575-Fixture-
  Daten (2027-02-14 E2E-Kurs, Price 250) — Zahlen immer gegen den
  GESAMTEN Org-Stand rechnen, nicht nur gegen die eigene Fixtur.
- Tab-Rendition: /lightning/n/<Tab> laedt die Seite (Titel), aber
  AppPage-Inhalt braucht Aktivierung/Platzierung (Setup-UI) — wie
  580er Recordpage. Named-Tab-Form gilt nur fuer bereits platzierte
  Seiten.
- Tooling-Query FlexiPage ist die verlaessliche Org-Existenz-Pruefung
  (Retrieve-CLI liefert fuer FlexiPage/LWC 'Nothing retrieved' —
  580-Befund, hier bestaetigt).

### commits
- 7bcf363 Fixtur + Lauf-Skript + AC5-Testklasse (auf 00edce6).