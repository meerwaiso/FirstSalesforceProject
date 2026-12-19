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
- [ ] Felder/ObjectMeta/VR/ListView copied+geschrieben
- [ ] Trigger+Handler
- [ ] 2 PS
- [ ] Layouts Delta
- [ ] Tests
- [ ] Deploy Test-Org
- [ ] PS-Assign + Readback
- [ ] PR + Handoff