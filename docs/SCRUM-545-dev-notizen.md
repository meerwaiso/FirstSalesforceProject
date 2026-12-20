# SCRUM-545 Notizen (Developer)

## Stand
- Worktree: ../FirstSalesforceProject-scr545, Branch feature/SCRUM-545-credit-limit (Base 56c7456 = Architect-Design).
- Design maßgeblich: docs/SCRUM-545-design.md. Architekt-Shape-Probes lagen unter
  ~/.hermes/profiles/architect-agent/cache/scratch/shape545/ (alle 10 Komponenten deploy-verifiziert, Job 0AfWU00000e4f5Z0AQ).
- ACHTUNG: Architekt-Scratch-VR war ALSDesign älter (fehlte OR(ISNEW(),...) und ISBLANK(Snapshot)).
  Implementiert wurde die Design-Doku-Fassung (Zeile 51-59) — die ist maßgeblich.

## Org-Fakten (vom Architect gemessen, Test-Org)
- StageName 10 Werte; späte Phase = Proposal/Price Quote + Negotiation/Review (User-Entscheidung 2026-12-19).
- Opportunity.object-meta.xml im Repo ist leer (<CustomObject .../>); Account hat KEINE object-meta im Repo → neu anlegen (enableHistory).
- Test-User-Bundle für Opp-Close/Revalue unter runAs (bewährt in SCRUM509DiscountApprovalTest REP_PS):
  445_Discount_Read, 445_Discount_Owner, 509_DiscountApproval_Rep, 445_DirectManager_Read, 445_Discount_System,
  319_OverdueOpportunity, 381_LeadFollowUp, 414_CloseDateOverdue, 416_OpenOpportunities, 440_Rueckrufwunsch,
  442_TestObjectAccess, 459_FollowupMonitoring_Read, 459_FollowupMonitoring_Write, 509_DiscountApproval_Write.
- Keine Contact-Inserts (Org-Drift ContactLeftGuardTrigger).

## Deploy-Strategie (Haus-Memory)
1. deploy start --test-level NoTestRun (Phase 1 Felder+ObjectMeta, Phase 2 Rest).
2. sf apex run test separat (SCRUM545* — each class einzeln per --tests, CLI 2.150.6).
3. PS zuweisen: CLI-User + Test-Accounts; Readback PermissionSetAssignment + Feld-Readback (fls-check.sh).
4. Validate RunSpecifiedTests für PR.

## Fortschritt
- [x] Felder/ObjectMeta/VR/ListView copied+geschrieben (VR nach Design-Doku, nicht nach Architekt-Scratch)
- [x] Trigger+Handler (OpportunityCreditApprovalTrigger + CreditApprovalHandler)
- [x] 2 PS (SCRUM545_Finance_Credit, SCRUM545_Sales_Credit_Read)
- [x] Layouts Delta (Account + Opportunity, Additional Information)
- [x] Tests (SCRUM545CreditGateTest T2-T5, SCRUM545CreditFlsTest T1)
- [x] Deploy Test-Org: Phase 1 Job 0AfWU00000e4gEX0AY (8/8), Phase 2 Job 0AfWU00000e4gG90AI-Fail(Description)>Fix>Success
- [x] Test-Lauf: SCRUM545CreditFlsTest 3/3 Pass, SCRUM545CreditGateTest 7/7 Pass (synchronous, je Klasse einzeln — --synchronous verbietet 2 Klassen)
- [x] PS-Assign + Readback: Finance+Sales PS je an devops-agent (005WU000017tEKLYA2) und Meerwais (005WU000017tBhRYAU); 4 PSA-Zeilen gelesen; fls-check.sh Account.Credit_Limit__c → "Sichtbar für devops-agent"
- [x] T6 FHT-Readback: FieldDefinition IsFieldHistoryTracked=true für BEIDE Account-Felder
- [ ] PR + Handoff

## Befunde (dieser Lauf)
- Repo-Manifest-Deploy mit `CustomObject:Account` ODER `Layout:Account-*` expandiert
  objects/Account/ inkl. flexiPages/SCRUM504_LastContact.flexipage-meta.xml →
  TypeInferenceError "Unexpected child metadata". Workaround: Scratch-SFDX-Projekt
  (Architekt-Befund 7) mit nur den benötigten Dateien — ~/.hermes/profiles/developer-agent/cache/scratch/deploy545-p1|p2.
  Die Repo-Manifeste bleiben korrekt (CI nutzt sie anders).
- Description-Limits: VR ≤255, PS ≤255 (bekannt, trotzdem gerissen — gemessen an diesem Deploy).
- Pre-Push-Hook: scripts/test-hygiene-gate.py verbietet Username/Email-Literale in User-Queries
  (Hausregel B) → fixtureUser per LastName-Query; User-IDs nach Insert aus der Liste nehmen.
- agent-field-access.py: Manifest mit CustomFields MUSS Agent_Field_Access als PermissionSet-Mitglied enthalten.
- Pre-Push-Hook verlangt: Agent_Field_Access neu generieren + committen (6 neue Felder, +30 Zeilen).