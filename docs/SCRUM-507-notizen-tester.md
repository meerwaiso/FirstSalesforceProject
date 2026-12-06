# SCRUM-507 Notizen (Tester) — Befunde, Werte, Stand

## Auftragslage

- Ticket SCRUM-507, Assignee tester-agent, Status Testen (Read-back 2026-12-06).
- PR #236, Branch feature/SCRUM-507-commission-statement, Head 9620051 (Architect-APPROVAL, Review 6209617341).
- CI Run 47625497213: grün, ausser Prod-Org Drift Gate (rot wegen SCRUM504LastContactTest — nicht dieses Ticket, Evidence im Architect-Review).
- Developer-Handoff: Deploy 0AfWU00000diLTh0AM (Metadata, NoTestRun), Suite danach 49/49 (Run 05mWU000002fo69YAA), 7 Testklassen.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-507 (detached @ 9620051).
- Notizen: Architect docs/SCRUM-507-notizen.md, Developer docs/SCRUM-507-notizen-dev.md, Design docs/SCRUM-507-design.md (autoritativ).

## AC-Liste (verbindlich, Kommentare 24326/24327/24328)

- AC1 Statement je Rep/Monat, genau eins; pro Deal: Nummer, Close-Datum, Rep-Anteil %, Satz, Anteilswert, Provisionswert.
- AC2 Gestufelte Raten — VERBINDLICHE TESTDATEN: Ziel 100.000, Base 5 %, Above 8 %, 80.000 bereits erreicht, Deal 50.000 → 20.000@5%=1.000 + 30.000@8%=2.400 = 3.400. Tester MUSS diese Zahlen reproduzieren.
- AC3 Qualified Sales = Summe der Prozent-Anteile gewonnener Deals im Quartal; eigener Anteil zählt zum eigenen Ziel, nicht zum Deal-Owner.
- AC4 Familiensatz; Deal über zwei Familien → zwei getrennte Zeilen.
- AC5 Split 60/40: jeder Rep nur eigener Anteil, Summe exakt 100 %.
- AC6 Split ≠ 100 % → Speichern verweigert, Meldung nennt Deal und Summe; Deal ohne gültigen Split nicht stillschweigend verworfen, sondern als not commissionable mit Grund gelistet.
- AC7 Clawback ≤90 Tage ab Ereigniszeitpunkt (PO-Auflage): Negativzeile im Ereignismonat, freigegebener Vormonat unberührt; >90 Tage kein Clawback.
- AC8 Unfreigegebene Folge aktuellem Stand; nach Freigabe Änderung erst im Folgemonat.
- AC9 Nur Manager darf freigeben; danach Lock für alle inkl. Admin (Business Rule); zweiter Freigabeversuch abgelehnt mit klarer Meldung.
- AC10 Sichtbarkeit: Rep nur eigene, Manager Team, Finance alle, andere keine. NEGATIVTEST gegen eingeschränkten User zwingend.
- AC11 Finanz-Übersicht: pro Team+Monat Gesamtprovision + Differenz zum Vormonat, ≥12 Monate. PO-Auflage: Playwright gegen die LWC (commissionFinanceOverview), NICHT gegen Report; Sichtregeln aus AC10 auch im Baustein.
- AC12 200 Deals gleichzeitig: Summen konsistent, keine doppelte/verlorene Zeile, genau ein Statement je Rep/Monat (Idempotenz via External Key).

## Permission Sets (5, je an devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com)

SCRUM507_CommissionRep / \_Manager / \_SalesOps / \_Finance / \_Admin (10 PSA-Zeilen, Dev-Readback).

## Eigene Befunde

### 2026-12-06 Testlauf Apex (eigener Lauf, nicht nur Dev-Readback)

- `sf apex run test` Run **707WU00001YkMbS** (Test-Org 00DWU00000oibVJ2AY, User devops-agent@cline.test):
  **49/49 Pass, 0 Fail, 0 Skip**, 173 s. Sieben Klassen: Engine 8, Clawback 4, Event 5, Fls 6, Infra 13, Lock 8, Split 5.
- Substanz geprüft (Test-Bodies gelesen):
  - AC2-Test nutzt die verbindlichen Zahlen (Ziel 100.000, 5 %/8 %, 80.000 vorab, Deal 50.000),
    assertiert genau 2 Zeilen (Schwellenkreuzung) + Total 3.400, liest Total aus der DB (nicht dem
    stale Return-Objekt — Rollup ist After-Trigger).
  - FlsTest baut echte Akteure (manager/owner/colleague/finance/salesOps + **outsider ohne PS als
    Kontrollfall**), setzt ManagerId, nutzt runAs — deckt AC10-Negativtest gegen eingeschränkte
    Akteure ab (Haus-Route (a), keine Lizenz nötig).

### Lizenzen (gemessen UserLicense, 2026-12-06)

- Salesforce **2/2 genutzt, 0 frei** → Design-Org-Schritt S4 (Test-User für AC10-UI) ist in dieser
  Org nicht ausführbar. AC10-Negativ läuft über Apex runAs (siehe oben) — das ist die Haus-Default-Route.

### BLOCKER: LWCs deployt, aber NICHT platziert (Defekt)

- In der Org vorhanden (LightningComponentBundle): commissionFinanceOverview (0RbWU000005Eagf0AC),
  commissionStatementActions (0RbWU000005Eagg0AC), beide 2026-12-05/06 von devops-agent.
- ABER keine Platzierung — zwei unabhängige Routen:
  1. Org: `sf org list metadata --metadata-type CustomTab` → 9 Tabs, KEIN Commission-Tab;
     `--metadata-type FlexiPage` → 13 FlexiPages, KEINE Commission-Page.
  2. Repo (Branch 9620051): `git ls-files | grep -iE "tabs/|flexipage"` → nur andere Tickets
     (SCRUM504, Customer_Duplicate_Overview, …), keine Datei für die beiden LWCs.
- Konsequenz:
  - **AC11 nicht abnahmefähig**: PO-Auflage (Kommentar 24330) sagt Playwright gegen DIE ANSICHT —
    die Ansicht ist für keinen User erreichbar (kein Tab, keine AppPage).
  - **AC9/AC8-UI-Pfad tot**: Freigegen- und Neuberechnen-Button existieren nur in
    commissionStatementActions (Record-Page-Target) — ohne FlexiPage rendert sie nirgends.
  - **AC1-UI-Pfad**: Commission_Statement\_\_c hat keinen Tab — Reps können Abrechnungen nicht
    navigieren (nur per direktter Record-URL, und auch da rendert die Action-LWC nicht).
- Engine/Logik ist dadurch NICHT in Rede: 49/49 grün. Der Defekt ist reine Placement-/Konfig-Lücke.
- Fix gehört zum Developer (Konfiguration ≠ Test-Artefakt; Tester deployed keine Config).

### 2026-12-06 UI-Abnahme-Runde (SCRUM-508-Platzierung deployed, PR #237 / Head 651ae46)

- **Tab-URL-Fakt:** Finanz-Tab = **/lightning/n/Commission_Finance_Overview**.
  /lightning/t/Commission_Finance_Overview leitet auf die Startseite um (gemessen
  zweimal: Probe + Spec). Die Dev-Notiz auf dem 508-Branch nennt /lightning/t/ — falsch.
- Statements-Tab rendert als Object-Home: /lightning/o/Commission_Statement\_\_c/home
  (Recent-Liste; nach Launcher-Klick gemessen).
- **Record Page NICHT aktiv:** Commission_Statement_RecordPage ist deployt, aber nicht
  Org-Default → Standard-Layout, keine Aktions-Karte. Die Zeichenkette
  „Provisionsabrechnung" auf der Seite ist das OBJEKTLABEL im Highlight-Panel —
  kein LWC-Beweis (False-Positive der Probe v1; Karte rendert nicht:
  button_freigeben=false, button_recalculate=false, total_label=false).
  Haus 460 / SCRUM-504-Präzedenz (Architect 24294(2)): Aktivierung = Setup-UI-Schritt,
  User-Aktion → offener Punkt, blockiert nur AC8/AC9-UI (Semantik = Apex, 49/49).
- Layout-Zeigt nur: Abrechnungs-Nr, Owner, Abrechnungsmonat (+Created/Modified By).
  Total_Commission**c/Status**c/Team_Name\_\_c liegen NICHT im Layout (keine Layouts im
  Repo) → Record-Page-Test assertet nur Gerendetes (Dump-Beleg im Spec-Log).
- **AC11-E2E GRÜN:** 13 Kopfzeilen (Team + Jan 26…Dez 26), Zeile „Ohne Team",
  Nov-Zelle „500,00 (+500,00)", Dez-Zelle „1.000,00 (+500,00)", Jan-Delta „—".
  (TABLE_DUMP im Spec-Log; Seed-Zahlen über echte Engine: Ziel 100.000 Q4, 5 %/8 %.)
- Cleanup verifiziert: POST_RUN_COUNT statements_total=0, fixture_deals_remaining=0.
- Auto-Nummer der Statements wird über Sweeps NICHT wiederverwendet
  (CS-000000 → CS-000003 über mehrere Läufe) — Spec fragt nach Monat, nicht nach Name.
- Seed: tests/e2e/scr507-seed.apex (echte Engine + Selbstprüfung 500/1000, idempotent);
  Cleanup: tests/e2e/scr507-cleanup.apex (Kind-vor-Elternteil, Approved-Guard).
- Lizenzen erneut bestätigt: Salesforce 2/2, 0 frei (UserLicense-Query).

### Test→AC-Mapping (alle grün in meinem Lauf 707WU00001YkMbS)

- AC1: ac1/ac2/ac12-Tests (Statement-Felder, genau eins je Rep/Monat) — Engine; UI: Record erreichbar (Spec)
- AC2: ac2_thresholdCrossing_splitsIntoTwoLines_totalIs3400 — Engine
- AC3: ac3_repShareCountsTowardOwnTarget_notDealOwner — Engine
- AC4: ac4_differentProductFamilies_produceSeparateLines — Engine
- AC5: ac5_dealWithInvalidSplitIsExcludedAndFlagged (+ ac6_validSplitSaves) — Engine/Split
- AC6: t3*splitSumNot100_rejectedWithDealAndSumInMessage, ac6*\* (4 Tests), ListView-Nicht_Abrechenbare_Deals — Split
- AC7: ac7_reducedDealClawsBackOnlyTheDifference, t4_tag89 (Negativzeile), t4_tag91 (keine) — Clawback
- AC8: ac8_regenerateAllowedForDraft_rejectedForApproved, ac8_salesOpsRegenerateRunsInSystemContext..., op3_unapprovedOriginalMonth — Lock/Infra/Clawback
- AC9: ac9_approveIsTheOnlyPathPastTheLock, ac9_approvedCannotBeFlippedBackToDraft, ac9_secondApproveRejected, t2_adminCannotEdit*, t3_lineOfApproved* — Lock
- AC10: ac10_fieldLevelSecurityPerRole, ac10_financeSeesAllStatements, ac10_managerSeesTeamStatementViaShare, ac10_salesOpsCannotWriteAStatement, t7_repCannotSeeForeignStatement, t7_repSeesOwnStatement — Fls
- AC11: financeOverview_returnsATwelveMonthSeriesPerTeam, financeOverview_withoutPermissionSetReturnsNoAccess — Infra (Apex-Ebene grün; **UI-Abnahme nach PO-Auflage blockiert durch Placement-Lücke**)
- AC12: ac12_200DealsInOneQuarter_singleRunStaysInsideLimits, t1_secondRunForSameRepMonth (Idempotenz), t6_rounding — Engine
