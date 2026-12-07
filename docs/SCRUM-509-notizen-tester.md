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

## E2E (AC7/AC10) — Runde 2 (2026-12-07)

- **Panel-Aktivierung VERIFIZIERT**: DRQ-0003 rendert die FlexiPage (Standard-Layout weg),
  c-discount-approval-panel vorhanden (Shadow offen), alle 6 Label-Marker true.
- **ABER alle Werte leer** (kein Opportunity-Name, kein 20 %, kein Pending, keine
  Approver-Name, tbody leer, KEINE '-'-Fallbacks, kein Error-Text).
- Belegkette (→ SCRUM-512, id 15055, Blocks-Link auf 509, Developer-Agent):
  - Aura-Intercept (\_probe509b): DiscountApprovalController/load → SUCCESS mit VOLLEM Payload
    (DRQ-0003, 20.00, Pending, Manager, Meerwais, 1x Submitted, canDecide=false, withoutDiscount=12500).
  - DOM-Dump (\_probe509c): Template-Struktur exakt wie Branch-HTML, Bindings leer.
  - Org-Retrieve des Bundles == Branch e61ca92 (nur EOF-Newline-Diff).
  - Branch-JS: this.data EINE Zuweisung (L35) mit Mapping+'-'-Fallbacks → beobachtetes
    DOM fuer Branch-Stand nicht erzeugbar ⇒ stale compiliertes Bundle (Compile-Cache).
  - Anon-Apex als CLI-User: load() liefert vollen Payload.
- Fix-Vorschlag (512): Bundle mit identischem Source neu deployen; Verifikation \_probe509c.
- **Spec geschrieben**: tests/e2e/SCRUM-509-discount-panel.spec.ts (3 Tests: AC7-Werte
  [blockiert durch 512], AC5-Buttons-abwesent, AC10-ListView). List-View-Spalten gemessen:
  Opportunity**c, Requested_Discount_Pct**c, Status**c, Current_Level**c, Current_Approver**c,
  Reminded**c; filterScope=Mine; KEINE Name-Spalte.
- Erwarteter Lauf vor 512-Fix: AC5 + AC10 gruen, AC7 rot (dokumentierter Blocker).
- **Tatsaechlicher Lauf 2026-12-07 11:02** (Log .e2e-run/logs/SCRUM-509-discount-panel-20261207-110206.log):
  **2 passed, 1 failed of 3** (32 s) — AC5 gruen, AC10-ListView gruen (Pending + RB-6 share probe
  sichtbar), AC7 rot am ersten Werte-Assert ('RB-6 share probe' unsichtbar) = SCRUM-512-Lage.
  Commit lokal: 2ddcee0 auf tester/SCRUM-509-round2 (Push erst in der Sign-off-Runde,
  damit Story-Head e61ca92 bis dahin der gruen-ci-Merge-Kandidat bleibt).

## Runde 3 (2026-12-07): 512-Ne-Deploy verifiziert — NEGATIV, Plan B noetig

- Developer-Fix (24418): Ne-Deploy identischer Source, 0AfWU00000djZb30AE Succeeded,
  alle 3 Dateien Changed; Architect-Freigabe (24419); 512 -> Testen/tester-agent.
- **Re-Verifikation negativ** (alle Marker weiter false):
  - \_probe509: Value-Marker alle false, Label-Marker 6/6 true.
  - \_probe509d: 25 s Grace -> kein Spaet-Rendering (tbodyRows 0); pageErrors leer;
    Konsole nur 2 hueltliche Warnungen -> kein JS-Fehler, kein Error-Div.
  - \_probe509e: 19 JS-Ressourcen geprueft — KEINE enthaelt 'Deal without the discount'
    (compiliertes Artefakt nicht als adressierbare .js ausgeliefert).
  - Tooling: genau EIN Bundle 0RbWU000005ElaT0AS (LastModified 10:10:41Z), genau 3
    Ressourcen (html/js-meta/js), alle 10:10:41Z, keine geloescht -> KEINE Doppel-ID.
  - LightningComponentResource.Source (js) vs Branch: IDENTISCH bis EOF-Newline (2976 B).
- Tooling-Facts (VERIFIED): LightningComponentBundle + LightningComponentResource sind
  tooling-fragbar; Resource-Felder: FilePath/Format/Source/IsDeleted (NICHT Path).
  `sf sobject describe -s <Typ> -t` — Typ ist -s-Flag, kein Positional-Argument.
- **Schlussfolgerung**: gespeicherter Source korrekt+frisch, Compilierung angestossen,
  ausgeliefertes Artefakt bleibt verhaltensmaessig stale -> Plan B (Bundle loeschen +
  frisch deployen; neue Component-Id umgeht Cache-Schluessel). Doppel-ID vornegativ.
- Routing: 512 zurueck an Architect (In Ueberpruefung 31), dann Developer.
  509 bleibt Testen/tester-agent, blockiert; DevOps nicht mergen (Kommentar posten).
- Spec-Lauf nach 512-Fix-Versuch: 2/3 (AC5+AC10 gruen, AC7 rot — wie erwartet).
- Probes d/e lokal auf tester/SCRUM-509-round2 (Commit folgt).

## 511 + Gate-Lage

- SCRUM-511 (Drift-Gate rot wegen 504.ac4): Rerun 47778510856 auf e61ca92 = **completed/success**
  → gemäss Entscheidungsbaum transient geschlossen (Kommentar 24416, Transition Erledigt).
  Keine known-reds-Zeile. CI-Merge-Kriterium fuer 509 erfuellt — ABER: DevOps wartet auf 509-Sign-off.
- 509-Kommentar 24417: Runde-2-Befund + 512-Referenz + DevOps-Hinweis (nicht mergen).

## Befunde / Fazit

- Runde 2: 509 NICHT sign-off-faehig. Blocker = SCRUM-512 (stale compiliertes LWC-Bundle).
  Nach Fix: Spec erneut laufen lassen (AC7 muss kippen), Coverage-Tabelle posten,
  an DevOps/Deployment uebergeben. Apex 44/44 bleibt Gruen-Beleg der Semantik.
