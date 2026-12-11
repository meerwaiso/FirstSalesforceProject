# SCRUM-527 — Notizen (Developer)

Arbeitsnotizen, damit Kompression keine Befunddetails frisst. Spec: `docs/SCRUM-527-design.md` (autoritativ).

## Setup
- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/worktrees/SCRUM-527`, Branch `feature/SCRUM-527-forecast` (von origin/master @ 1645664, Architect-Commit a2b0fe7).
- Commit-Identität: `git -c user.name='developer-agent' -c user.email='developer-agent@cline.de' commit ...` (Repo-Config = devops-agent).
- Test-Org = devops-agent@cline.test (Connected), Prod-Org existiert — nie anfassen.
- API-Version 67.0 (sfdx-project.json). Trigger-Metas im Repo: 62.0/63.0 gemischt — ich nehme 67.0.

## Design-Entscheidungen mit Abweichung (im Handoff-Kommentar melden)
1. **Unique_Key__c = `Subject|Type|Quarter`** (Design sagt `Subject|Quarter`): ein User kann Rep UND
   Manager sein → Key-Kollision. Type im Key löst das, Snapshot bleibt `Subject|Type|Quarter|SNAP`.
2. **Manager-Zeile = eigener Subtree-INKLUSIVE eigener Deals** (Formel: Zeile(u) = Σ über subtree(u)
   der adjustsBase(v); adjusted = Override wenn Leaf-Rep mit Override, sonst eigene Basis).
   Subject_Type = 'Manager' wenn User Kinder hat, sonst 'Rep'. Eine Zeile je User×Quartal (kein
   Rep+Manager-Doppeltsein → keine Key-Kollision, Override-Logik bleibt 'nur auf Rep-Zeilen').
3. **Recompute = alle 8 Scope-Quartale je betroffener User** (nicht nur das betroffene Quartal):
   Trigger sammelt Owner-Paare, Service rechnet alle Quartale des Users neu → CloseDate-Verschiebung
   (altes+neues Quartal) und Owner-Wechsel fallen automatisch richtig aus, kein Pair-Vergessen möglich.
   Eine GROUP-BY-SOQL pro Chunk wie im Design gefordert.
4. **Batchable<User>** (echter Database.Batchable wie im Design), Payload = Map<UserId, Set<QuarterKey>>
   im Konstruktor; QueryLocator über betroffene User-Ids, 200er-Chunks.

## Org-Fakten (vom Architect vermessen, übernommen)
- Kalenderquartal (FiscalYearSettings Standard), ForecastCategory ohne Commit-Wert → Is_Committed__c.
- StageName: offen = Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision
  Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review; geschlossen = Closed Won, Closed Lost.
- 0/8 User mit ManagerId (Tester legt Hierarchie-Daten an).
- PS-Zuweisung nach Deploy: `sf org assign permset -n <PS> -o Test-Org -b <user>` an BOTH
  (devops-agent CLI-User + Meerwais Osmani) — fls-gate prüft BEIDE Namen.

## House-Patterns (verifiziert im Repo)
- PS: fieldPermissions + objectPermissions (neue Objekte brauchen objectPermissions Read!),
  kein `<includedPS>` in PermissionSet-Meta (das ist PermissionSetGroup — gibt es im Repo NICHT)
  → Manager-PS selbstgenugend (Read-Grants dupliziert + Override-Edit).
- Test: @TestSetup Account (eigene Transaktion), User+PSA-Inserts im Methodenkopf,
  fachliches DML INNERHALB System.runAs, Read-back in System-Kontext danach (SCRUM449OpportunityRiskFlsTest).
- fls-gate C: JEDE Testklasse, die ein neues Feld nennt, braucht System.runAs im Code.
- test-hygiene-gate: kein SeeAllData=true, keine feste User-Adresse in User-SOQL.
- Rebuilder-Button: WebLink displayType=button, linkType=javascript, openType=onClickJavaScript,
  sforce.apex.execute('<Klasse>','<Methode>',[]).
- Manifeste: manifest/scr527-phase{1,2,3}.xml, Member `Obj.Field` / `Obj` / `Obj.validationRule`?
  (ValidationRule-Member-Form noch zu verifizieren — House-Muster aus Stage_Stall_Limit suchen.)

## Deploy-Reihenfolge (Memory-Regeln)
- Phase 1: CustomObject + CustomField + ValidationRule (felderzuerst, dann PS).
- Phase 2: PermissionSet + ApexClass + ApexTrigger + LWC + ReportType + WebLink.
- Phase 3: Testklassen — Deploy mit RunSpecifiedTests ODER NoTestRun + separater Test-Run.
- Validate IMMER zuerst: `sf project deploy validate --manifest <f> --target-org Test-Org`
  (Phase 1: --test-level NoTestRun, da keine Apex; Phase 2/3: RunSpecifiedTests).
- `--tests` pro Klasse wiederholen (CLI 2.150.6: komma-Liste = EIN Name).

## Offene Prüfpunkte
- [ ] Share-Insert `Forecast_Line__Share` RowCause=Manual im ersten Test beweisen (Design).
- [ ] ReportType-Spalten nach Deploy via Analytics-API verifizieren.
- [ ] ValidationRule-Member-Form im Manifest klären.