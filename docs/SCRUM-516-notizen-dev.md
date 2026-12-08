# SCRUM-516 Notizen (Developer)

Architect-Notizen: docs/SCRUM-516-notizen.md. Design: docs/SCRUM-516-design.md (Commit e9fefdc).
PO-Bestaetigungen (Ticket-Kommentar 24480): OP-1=R1 (Config READ fuer alle, EDIT/Tab nur Marketing),
OP-2 (Interesse = abgeschlossene Tasks), OP-3 (Ein-Klick-Sortierung).

## Worktree / Branch
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/SCRUM-516-wt
- Branch: feature/SCRUM-516-lead-scoring (von origin/master 210314d, remote-verifiziert)
- Org: Test-Org (CLI-User devops-agent@cline.test), API 68.0, sfdx sourceApiVersion 67.0

## Repo-Fakten (gemessen, fuer diesen Build)
- Trigger/Class meta: apiVersion 62.0 (Haus-form, alle bestehenden).
- Feld-Columntoken in ListViews: custom = `Lead.Field__c` (Nachfassliste), Standard = `PLURAL.FIELD`
  (CASES.CASE_NUMBER, CONTACT.LAST_NAME, ACCOUNT.NAME, CORE.USERS.ALIAS). Mine-Scope bewiesen:
  My_Discount_Requests (Discount_Request__c.Opportunity__c etc.).
- WebLink an Layout: `<customButtons>Name</customButtons>` im Layout (Contact-Layout Zeile 3).
- WebLink-Form: objects/Contact/webLinks/Rebuild_Offene_Faelle.webLink-meta.xml (linkType=javascript,
  openType=onClickJavaScript, displayType=button, availability=online, confirm()+sforce.apex.execute,
  KEIN confirmation-Element).
- Rebuilder-Pattern: CaseOpenCountRebuilder (Database.Batchable+Stateful, QueryLocator Vollbestand,
  Chunks 200, startRebuild() static, without sharing, Run-Log CaseRebuildRun__c).
- Config-Cache-Pattern: LeadOwnerDistributionConfig.loadOnce() (per-Transaktion, catch alles ->
  loadFailed sichtbar, describe().isAccessible()-Check).
- Fresh-sObject-Update-Pflicht (Haus 459): `new Lead(Id=..., Lead_Score__c=...)` — update schreibt
  sonst jeden gecachten Field, einer may unwritable sein.
- Savepoint-Wrap fuer Trigger-DML exists: Database.setSavepoint()/Rollback (gemessen 476).
- PS-Form: fieldPermissions/objectPermissions/classAccesses/tabSettings (SCRUM367 PS hat tabSettings
  <tab>CaseRebuildRun__c</tab><visibility>Visible</visibility>). KEIN User-objectPermissions-Eintrag
  (Test-Org verworft, Haus 483).
- Config-Objekte mit ReadWrite-sharing: SalesRegionAssignment__c, DiscountApprovalManager__c,
  Decision_Maker_Rule__c, Stage_Stall_Limit__c. Discount_Approval_Config__c = Private + PS viewAllRecords.
- fls-gate.py: (A) neues Feld ohne PS-Ewaehnung -> rot; (B) PS ohne Zuweisung an "Meerwais Osmani"
  UND "devops-agent" -> rot. Testklassen, die neue Felder ohne System.runAs anfassen -> rot.
- apex-gate.sh: --base origin/master --tests <Klassen>; 3 Stufen (validate check-only 75%-Coverage
  Delta, org==branch body, sf apex run test).
- Test-Setup-Muster (SCRUM487OwnerDistributionTest): mkTestUser (Standard User Profile), lookupPs
  (assert PS deployt), assignPs, Setup-DML strikt VOR Geschaefts-DML, Geschaeftliches in runAs.
- Lead-Layout: Sections Lead Information / Address / Additional / Nachfassung / Dublettenpruefung /
  Datenqualitaet / Property Distribution / System Info / Description / CustomLinks.
- CompanySizeCarryHandler: nach Konvertierung wird an Account geschrieben; mein Score-Trigger auf
  Lead muss koexistieren (andere Felder/Objekt).
- PS-Zuweisung: sf org assign permset -n <PS> -o Test-Org -b <user>.

## Deploy-Reihenfolge (Haus + Memory)
1. CustomFields (Lead_Score__c, Lead_Score_Reason__c) + CustomObject Lead_Score_Config__c + Fields
   + ValidationRule -> validate, dann deploy (NoTestRun nicht noetig, aber: Tests, die PS-Metadaten
   asserten, laufen erst wenn PS deployt ist).
2. Layouts, Tab, ListView, WebLink.
3. Apex (Classes+Triggers) — deployt mit RunSpecifiedTests (eigene Tests) ODER NoTestRun + separater
   Test-Run (Memory: Test, die PS-Metadaten asserten, failt bei Deploy MIT Tests -> NoTestRun deployen,
   dann sf apex run test).
4. Permission Sets.
5. Zuweisungen in Test-Org + Readback (PermissionSetAssignment + fls-check.sh + ein Feld via Session).

## Offene Fragen / To-dos
- [x] ListView-Token gemessen (Deploy-Validator-Oracle, 2026-12-08): Lead-Name-Spalte =
      `FULL_NAME` (bloss, OHNE Prefix — LEAD.NAME/LEADS.NAME/LEAD.FULL_NAME alle rejected),
      andere Standard-Spalten = `LEAD.COMPANY`, `LEAD.LEAD_SOURCE`; Custom-Spalten =
      `Lead.Lead_Score__c` (Singular-Objekt-Prefix); Filter-Feld = `LEAD.STATUS`
      (blosses `Status` im Filter rejected: "Could not resolve list view column: Status").
- [x] Phase 3 Apex + PS geschrieben, Dry-Run gruen, committet (24dae12), deployed (NoTestRun).
- [x] PS-Befund: required fields (Signal__c, Points__c) DUERFEN KEINE fieldPermissions-
      Eintraege in PS haben ("You cannot deploy to a required field", gemessen 2026-12-08).
      Grant erfolgt ueber objectPermissions (allowRead/allowEdit). Beide PS korrigiert.
- [x] ApexClass-Befund: ohne .cls-meta.xml ist die Klasse in diesem Projekt NICHT
      source-backed ("No source-backed components present"). Meta-Dateien (apiVersion 62.0,
      status Active) fuer alle 6 Klassen angelegt — IMMER beide Dateien committen.
- [x] `exit` ist reserviert (Identifier name is reserved) -> Variable `exiting`.
- [ ] Tests gruen: sf apex run test (läuft, Background proc_626f80022b6b)
- [ ] PS-Zuweisung: Read+Config an devops-agent (005WU000017tEKLYA2) UND Meerwais Osmani
      (005WU000017tBhRYAU) — die einzigen zwei echten User in Test-Org (6 Systemkonten
      bleiben raus). Readback: PermissionSetAssignment-Query + fls-check.sh.
- [ ] Config-Seeds in Test-Org (Default-Punktwerte) + Backfill + AC5-Zahlen.
- [ ] OP-4: Lightning-Platzierung (FlexiPage/App Builder) = Org-Schritt; Classic-Layout im Repo.
- [ ] apex-gate.sh --base origin/master --tests SCRUM516LeadScoreTest,SCRUM516LeadScoreFlsTest
- [ ] PR + Handoff (4 Aktionen: Comment, Reassign, Column, Ping)