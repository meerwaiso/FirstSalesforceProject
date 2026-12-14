# SCRUM-529 Notizen (Architect)

- Survey: origin/master @ 6fccbc6 (2026-12-14).
- Haus-Pattern SCRUM-516 LeadScore ist die fast identische Form (Score 0–100,
  Config-Gewichtung, Rebuilder-Backfill, Read/Config-PS-Paar, Config-Trigger→
  executeBatch). Dateien: classes/LeadScoreConfig|Handler|Service|Rebuilder.cls,
  triggers/LeadScoreTrigger|LeadScoreConfigTrigger.trigger,
  permissionsets/SCRUM516_LeadScore_{Read,Config}.permissionset-meta.xml.
- 516-Belege für FLS: Config-Read läuft unter FLS des Acting Users (gemessen
  449/487/505) → loadOnce() mit loadFailed-Resilienz; Read-PS gibt Config-Read
  an alle (R1/OP-1). Score-Feld editable=false in PS, Trigger schreibt trotzdem
  (516 live).
- PS-Regeln: keine User-objectPermissions (516-Kommentar, gemessen 2026-11-29);
  Required-Felder nehmen keine fieldPermissions (505(a)); Formula-Felder nicht
  FLS-setzbar; Text-Formel ohne <length> (394).
- Config-Object-OWD ReadWrite = Haus 487/516. groupingsDown FLAT, scope=org
  source-persistabel, Report-Level-Sharing = Org-Schritt (394).
- Report-Spalten-Namen nie raten: sf api request rest
  /services/data/v62.0/analytics/reportTypes/Account (516/394-Lehre).
- Sprint-Feld über jira_get_issue (fields=...sprint) nicht zurückgegeben →
  PO gefragt.
- Worktree: /home/fino/.hermes/profiles/architect-agent/cache/scratch/wt-529,
  Branch feature/SCRUM-529-account-data-quality von origin/master.

# SCRUM-529 Notizen (Developer)

## Stand
- 2026-12-14: Ticket Assignee developer-agent, Status "In Bearbeitung" (zurückgelesen).
  Eigener Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-529 auf
  feature/SCRUM-529-account-data-quality (7b6c79e = Design-Doc, remote).
  Shared Checkout liegt auf SCRUM-424 mit fremden Änderungen — nicht dort arbeiten.

## Design-Kern (docs/SCRUM-529-design.md, voll gelesen)
- Config Data_Quality_Config__c: ReadWrite, 5 Number(3,0) Punkte_Branche/Website/
  Telefon/Adresse/Kontakt__c, Default 20, required=false, KEIN Seed (Service
  fällt auf Defaults zurück), genau ein Record "Standard", Service liest LIMIT 1.
- Account: Data_Quality_Score__c Number(3,0) Default 0; Data_Quality_Luecken__c
  Text(255) deutsche Labels kommagetrennt, leer wenn vollständig;
  Data_Quality_Anzeige__c Text-Formel IF(Score<50,"UNVOELLLSTAENDIG","") ohne length.
- Score = round(100 * Σ(vorhandene Gewichte)/Σ(alle Gewichte)); Schwelle 50 fest.
- Trigger: AccountDataQualityTrigger (Account a-i/u; Industry, Website, Phone,
  Street, City, PostalCode, Country old-vs-new), ContactDataQualityTrigger
  (Contact a-i/u/d; Email geändert ODER AccountId geändert old+new; delete→old.AccountId),
  DataQualityConfigTrigger (a-i/u → Cache invalidate + executeBatch(Rebuilder,200) in try/catch).
- Klassen: AccountDataQualityService (einzige Definition, without sharing,
  loadOnce-Cache, Aggregate Contact WHERE Email!=null GROUP BY AccountId in
  200er-Chunks, DML nur bei echter Änderung, Savepoint-Wrapper Haus 476,
  fresh sObjects Haus 459), AccountDataQualityHandler (try/catch niedrigst),
  AccountDataQualityRebuilder (Batchable+Stateful, QueryLocator GESAMTER
  Account-Bestand, 200er-Chunks, startRebuild()-Helper).
  ⚠️ QueryLocator SELECT muss ALLE gelesenen Felder enthalten (516-Lehre).
- Layouts: Account-Account Layout + Account-Account (Sales) Layout.
  Tab Data_Quality_Config__c (CustomTab, sichtbar nur via Config-PS tabSettings).
- Report Kunden_Datenqualitaet → reports/Sales/: reportType Account, scope org,
  Filter Score lessThan 50, groupingsDown Owner (FLAT), Sort Score Asc,
  Spalten Owner/Score/Lücken. ⚠️ API-Namen via Analytics-API verifizieren.
- PS-Paar: SCRUM529_AccountDataQuality_Read (Account-Score+Luecken read/edit=false;
  Config objectPermissions allowRead nur; 5 Gewicht-Felder read/edit=false;
  classAccesses Service/Handler/Rebuilder; keine User-objectPermissions;
  Formula-Feld KEIN Eintrag) + SCRUM529_AccountDataQuality_Config
  (Config allowRead/Create/Edit, kein Delete; 5 Felder editable+readable;
  tabSettings Visible; classAccesses Rebuilder/Service).
- Deploy-Reihenfolge (516-Haus): Phase1 CustomField+CustomObject, Phase2
  Layout+Tab, Phase3 Apex+PS (NoTestRun, dann sf apex run test separat).
- Zuweisung Read-PS: CLI-User + menschlicher Test-Account; Readback PSA in
  Handoff. Backfill Test-Org: Rebuilder anonymous, Readback
  COUNT WHERE Data_Quality_Score__c=null → 0.

## Befehle/Umgebung
- Org-Alias: `sf org list` prüfen (Test-Org).
- 516-Testklassen im Repo: SCRUM516LeadScoreTest.cls, SCRUM516LeadScoreFlsTest.cls (Form-Vorlage).

## To-dos
- [ ] Test-Form-Vorlage lesen (SCRUM516LeadScoreTest / FlsTest)
- [ ] Text-Formel-Beispiel ohne <length> (Account-Feld 394-Nachweis)
- [ ] Report-Typ-Spalten via Analytics-API verifizieren
- [ ] Implementieren: Object+6 Felder, 3 Trigger, 3 Klassen, Layouts, Tab, 2 PS, Report, Tests
- [ ] Manifeste, validate, deploy (Test-Org), PS zuweisen, Backfill, Readbacks
- [ ] Commit/push/PR + Jira-Handoff (comment, assign, column, ping)