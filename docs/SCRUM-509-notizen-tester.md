# SCRUM-509 Notizen — Tester-Agent (Discount Approval)

## Ticket-Fakten (Stand 2026-12-07)

- Story, Status **Testen**, Assignee **tester-agent** (Read-back). 12 ACs (Beschreibung).
- PR #239, Branch feature/SCRUM-509-discount-approval, **Code-Head eb90d65**, Doku-Head **b3eb692**.
- Architect APPROVED (24407, Runde 2, RB-1..RB-6 verifiziert). CI auf eb90d65: Run 47719075624 = 5/5 grün.
  CI auf b3eb692: Run 47762898250 war **in_progress** (Abfrage 2026-12-07 ~08:0x) — DevOps: Merge erst wenn grün.
- Test-Org: 44/44 (Developer-Run 707WU00001Yqbpg): SCRUM509DiscountApprovalTest, SCRUM509DiscountFlsTest,
  SCRUM445DiscountApprovalTest, SCRUM445DiscountFlsTest.
- Org-Setup (RB-6, gemessen): Config-Singleton a0NWU00002H9Etq2AF (Level2=Meerwais 005WU000017tBhRYAU,
  Reminder 2, Grace 2, Reapproval 10); EIN Base-Band a0QWU00000j3bxF2AQ (Schwellen 5/15/HoS=true);
  Schedule „Discount escalation nightly" (0 0 3 ?) registriert; PSA 5/5 (devops-agent + Meerwais).
  Probe-Fixtures DRQ-0000..0002 + Delegation a0PWU000007FPLR2A4 (zeitlich neutralisiert) stehen als benannte Fixtures.
- **SCRUM-510**: org-only defekte LeadOwnerTakeover-Klassen → Voll-Source-Validierung/RunLocalTests rot.
  Delta-Tests unberührt. → KEINE Voll-Regression; nur RunSpecifiedTests (Haus-Regel ohnehin).

## Architect-Testfokus (24407)

1. AC7/AC10 E2E — **erst nach FlexiPage-Zuweisung** (Discount_Request_RecordPage; ORG-SCHRITT,
   kein Metadata-Typ existiert). ABER: 508-Präzedenz — actionOverrides im object-meta.xml ist ein
   Deploy-Weg (Commission_Statement\_\_c, verifiziert 2026-12-06, Skill salesforce-platform-quirks).
   Erst messen: rendert das Panel schon?
2. AC9-Evidenz nach erstem 03:00-Fire (AsyncApexJob + Reminded/Escalated-Entries).
3. Negativ-Zugriffe mit ao1-Fixture + restricted-User-Negativtest (house rule) — Apex-Fls-Suite deckt ab.

## AC→Test-Mapping (Architect 24407, zu verifizieren durch eigenen Lauf)

AC1/AC2→ac1*ac2*bandRouting*managerApprovalUnlocksWon; AC3→ac3*twoLevel*headOfSalesAfterManager;
AC4→ac4*configChangeWithoutDeploy, ac4*configSingletonCore*rejectsSecondConfig; AC5→ac5*selfApprovalGuard*andDelegationGuards,
repWithoutApproverPS*cannotDecide; AC6→ac6*delegationWindowRoutesToStandIn, rb1*delegationDelete;
AC7→ac7*controllerLoad*viewAndVisibilityGuard (E2E folgt); AC8→ac8a/ac8b/ac8c; AC9→ac9*batchRemindsThenEscalates,
ac9*scheduler*executeDelegatesToBatch; AC10→sharing*ownerAndApproverSeeRequestForeignRepDoesNot, rb3*secondApproverHolder;
AC11→ac11*entryHistoryAppendOnly*updateAndDeleteBlocked, finance*cannotEditHistory; AC12→ac12*legacyOpportunityAutoRequestOnWonAttempt,
bulk*200*requests_oneSoqlOneEnqueue.

## Eigener Apex-Lauf (Tester) — 2026-12-07

- Run **707WU00001Yusuw**: outcome **Passed**, 44/44 (testsRan 44, failing 0, skipped 0),
  passRate 100 %, Execution 97,4 s, User devops-agent@cline.test. Deckt sich mit Developer-Angabe.
- House-Facts dabei: AsyncApexJob hat KEINE Spalten JobsCompleted/TotalJobs;
  CronTrigger per Tooling-Query nichtsupported („sObject type 'CronTrigger' is not supported“);
  `sf apex get test --test-run-id 707…` liefert Verdict in result.summary (outcome/passing/failing).

## AC9-Evidenz (erster 03:00-Fire) — gemessen 2026-12-07

- **DiscountApprovalEscalationBatch lief 2026-12-07T02:00:30Z (= 03:00:30 CET)** — 2 Jobs
  (Scheduler + Batch, 707WU00001YsLiWYAV / 707WU00001YseuyYAB), beide **Completed, 0 Errors**.
- ABER: keine neuen Entries (neuester Entry ENT-0004 vom 06.12. 22:44Z), DRQ-0003 Reminded\_\_c=false.
  Ursache (erwartungskonform): alle Fixtures am Sa-Abend 06.12. erstellt; Schwelle = 2 _Arbeitstage_
  (Reminder 2, Grace 2) → zum Fire-Zeitpunkt waren 0 Arbeitstage vergangen → Batch durfte nichts tun.
  **Erste echte Reminded-Evidenz frühestens Fire 08.12./09.12. 03:00** — dann nachmessen.
- Semantik selbst ist unit-belegt: ac9_batchRemindsThenEscalates, ac9_scheduler\*executeDelegatesToBatch.

## Panel/FlexiPage-Status — GEMESSEN (Probe \_probe509, 2026-12-07 ~08:1x)

- FlexiPage **Discount_Request_RecordPage** (0M0WU00000FMtzh0AD) existiert in Test-Org
  (created by devops-agent, 2026-12-06) — aber **NICHT aktiv**:
  Probe auf DRQ-0003 (a0RWU00000Aocyn2AB, Owner=CLI-User → sichtbar): Standard-Layout
  (Related|Details, alle Felder mit Edit-Links), PANEL_MARKER alle 5 Panel-Marker **false**
  ("Requested discount"/"Approval history"/"Current approver"/"Reason (rep)"/"Deal without the discount").
- Branch-Inhalt: flexipages/Discount_Request_RecordPage.flexipage-meta.xml ✓,
  aber **KEINE actionOverrides** in objects/Discount_Request**c/Discount_Request**c.object-meta.xml
  → der 508-Aktivierungsweg wurde hier nicht angewandt.
- ⇒ AC7/AC10-E2E blockiert bis Aktivierung. Zwei Wege:
  (a) actionOverrides View→Discount_Request_RecordPage (508-Präzedenz, deployt, CI-überprüft,
  überlebt nach Prod ohne Handklick) — Umsetzer: Developer-Agent;
  (b) Setup-UI-Zuweisung Org-Default (504-Präzedenz) — User-Aktion, muss in Prod wiederholt werden.
  Entscheidung + Mechanismus-Wahl: Architect-Agent (24407 hatte nur "ORG-SCHRITT" entschieden).

## CI auf Doku-Head b3eb692 (Run 47762898250, created 06:19:54Z)

- Stand ~08:3x: 4/5 success (Lint advisory, README, Apex-independent, Metadata/Session-Smoke);
  **Prod-Org Drift Gate in_progress seit >2h** — DevOps: Status vor Merge prüfen (klemmt?).

## Negativ-Tests (house rule) — in den 44 enthalten

- grep der 509-Testklassen: 4+ Negativ-Methoden (rb3*WithoutInvolvement/seesNothing,
  selfApproval*, *WithoutApproverPS/cannotDecide, *cannotEditHistory) — alle im 44/44-Lauf Passed.

## E2E (AC7/AC10)

- Blockiert (siehe Panel-Status). Spec wird nach Aktivierung geschrieben (Probe-first erfüllt:
  \_probe509.spec.ts + Marker-Tabelle dokumentiert).

## Befunde / Fazit

- (folgt)
