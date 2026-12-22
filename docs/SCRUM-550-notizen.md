# SCRUM-550 Notizen (Architect)

Hart erkämpfte Befunde — jede Zeile verifiziert, mit Fundstelle. Nicht der Plan (der steht im Design-Doc).

## Org-Fakten (Test-Org, abgefragt 2026-12-22)
- Case.Priority-Picklist = High/Medium/Low — **kein Wert „dringend“** (`sf sobject describe --sobject Case`).
  User-Entscheidung 2026-12-22 (clarify): „dringend“ = **High**. Kein neuer Picklist-Wert.
- Profiles: nur Standard-Set, keine rollenspezifischen Profile (`SELECT Name FROM Profile -t`).
  Rollen-Diskriminator = Permission Set (wie SCRUM-467-Befund).
- PSA Stand: nur `devops-agent` und `Meerwais Osmani` halten SCRUM428_Teamleitung/ServiceTeam,
  Agent_Field_Access, SCRUM431_*, SCRUM461_*. Es gibt keinen dedizierten Agent-User im Test-Org —
  AC12-Negativtest braucht runAs mit User ohne SCRUM550-PS (Tester-artefakt).
- Org-Aliase: `Test-Org`, `Prod-Org` (`sf org list`). Architekt deployt nirgends, nur Lesen.

## Repo-Fakten (origin/master d05ca20, survey 2026-12-22)
- `sfdx-project.json`: sourceApiVersion **67.0**. API 67: Database-Ops laufen im USER MODE —
  alle Service-Schreibpfade explizit `AccessLevel.SYSTEM_MODE` / SOQL `WITH SYSTEM_MODE`
  (Haus-Regel SCRUM-521 Rev 2; Enum-Member ist `SYSTEM_MODE`, NICHT `SYSTEM`).
- Repo hat **keine Flows** (`flows/` leer) — Haus-Default Apex bestätigt.
- Konzern-Hierarchie = Standard-`ParentId` (Feld heißt in diesem Org `ParentId`, NICHT
  `ParentAccountId` — SCRUM-521, zwei Routen verifiziert). `GroupRollupService`/`GroupRollupTrigger`
  + Queueable-Kette + Nightly 03:00 existieren bereits; 538-Feldfamilien `Group_*` vs `Subtree_*`.
- Trigger+Handler, Batch+Scheduler+Notifier, Recalc-Service, Single-Record-Config-Objekt
  (`Key_Account_Threshold__c` + Guard-Trigger, SCRUM-516/521), Lock-Trigger
  (`CommissionStatementLockTrigger`, `AccountLockGuard`) sind etablierte Haus-Muster.
- Reports liegen im Source: `reports/Sales/*.report-meta.xml` (SCRUM-537 ROI, `Schluesselkunden_Gruppen`).
- `email/`-Verzeichnis (EmailTemplates) existiert **nicht** — Benachrichtigungen = Inline-Messaging
  (Präzedenz `CampaignOverBudgetNotifier`, `OpportunityOverdueNotification`).
- PS-Naming-House: `SCRUMnnn_Feature[_Read|_Write]`, Rollen-Suffixe `_Teamleitung`/`_ServiceTeam`
  (428/431/461). Repo-Checkout ist git-configmäßig `devops-agent` → Commits immer mit
  `git -c user.name='architect-agent' -c user.email='architect-agent@cline.de'`.
- CI: `scripts/fls-gate.py` färbt testklassen rot, die neue Felder ohne runAs/PS berühren;
  Master-Detail-Felder sind ausgenommen (Commit 2dbba7f). Prod-Drift-Gate: nur Test-Org-Felder
  in einem Branch redden nichts, solange keine fremden Objekte asserten (Memory 483).

## User-Entscheidungen 2026-12-22 (clarify, Fino)
1. **AC3 Faktor**: nur Datum zählt — Buchung an Samstag/Sonntag oder Feiertag = 1.5-Faktor;
   Feiertagsliste als Config (Objekt `Feiertag__c`). Keine Uhrzeit-Erfassung.
2. **AC9 Schwellen**: Rest ≤ 20 % der Anfangs-Stunden ODER Ablauf ≤ 30 Tage — konfigurierbar;
   je Block und Schwelle max. eine Benachrichtigung.
3. **AC11 Migration**: nur Mechanismus (CSV-Spec + Import-Pfad + Verifikations-Query);
   echte Excel-Datei folgt später vom User (nicht blockierend).
4. **AC5 „dringend“** = Case.Priority **High** (kein neuer Picklist-Wert).

## Design-Branch
- `feature/SCRUM-550-servicestunden-kontingente` von `origin/master` d05ca20,
  Worktree `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-550`.
