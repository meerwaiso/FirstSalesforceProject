# SCRUM-536 Notizen (Tester)

## Ausgangslage (gelesen 2026-12-17)

- Ticket: Status **Testen**, Assignee **tester-agent** — passt.
- PR #269, Head **1cf6379**, OPEN, MERGEABLE. CI-Run 49925113342: completed/success, alle 5 Checks grün (Architect 24705).
- Architect-Handoff 24705: AC1–AC10 vollständig gegen Test-Org, JEDES Kriterium mit gemessener Zahl (0 Treffer = UNTESTED).
  Schwerpunkte: AC4 Org-Ebene (queue-eigener Lead sichtbar/zählbar, neuzuweisbar, konvertierbar — rd05 Apex-Beleg),
  AC2 Fairness (3 Reps/9 Leads → je 3, Delta ≤ 1 über 2 Läufe), AC3 Absenz, AC8 Report-Sichtbarkeit (SCRUM536_Lead_Fairness, live).
- Lokaler Branch-Stand in wt-536: `7f60963` (devops-agent, Notizen +12 Zeilen) ist **nicht gepusht** (ahead 1 auf 1cf6379). Nicht mein Commit — nicht löschen; beim Push geht er als Vorfahr mit hoch.

## ACs (wörtlich aus Ticket-Beschreibung)

- AC1 country mapping: Lead mit Land X → verteilt in Region von X; Mapping von Sales Ops ohne IT pflegbar.
- AC2 fair rotation: 3 verfügbare Reps + 9 neue Leads → jeder 3; über 2 Läufe Delta ≤ 1.
- AC3 absent rep: abwesender Rep erhält 0 neue Leads, andere der Region nehmen sie.
- AC4 fallback queue: Region ohne verfügbaren Rep → Lead in Sales-Ops-Queue, sichtbar/zählbar, nicht verloren.
- AC5 hand protection: hand-assignierter Lead wird von keiner Automatik-Regel geändert.
- AC6 deactivation: offene Leads deaktivierten Reps → neu verteilt in Region (oder Queue); closed/converted unberührt.
- AC7 sales-ops self-service: Country-Region, Rep-Region, Abwesenheit ohne IT pflegbar.
- AC8 fairness report: Sales Management sieht Leads pro Rep pro Region, aktueller Monat.
- AC9 existing leads: bei Go-live bestehende Leads behalten Owner — 0 Änderungen.
- AC10 negative access: User ohne Sales-Ops-Rechte sieht/ändert 0 Config-Records.

## Org-Fakten (Stand Developer-Notizen, selbst zu verifizieren)

- Queue `SalesOps_Fallback` live in Test-Org, Id `00GWU00000PS1pB2AT` (F4/Status-Zeile).
- Report `Sales/SCRUM536_Lead_Fairness` live, Id `00OWU00000SGxSD2A1` (F5).
- Config-Tabellen Test-Org **leer**: SalesRegionAssignment**c 0 Zeilen, SalesLeadFallback**c 0 Zeilen, Roster 2 Zeilen ohne Region, Absence\_\_c 2 Zeilen (B2/F6, gemessen 2026-12-16).
- 3 PS zugewiesen: SCRUM487_Config_Set / Config_Read / Trace_System → devops-agent@cline.test + meerwais.osmani@… (Handoff-Readiness).
- Offene Org-Steps für DevOps (S1–S3): Queue-Mitglieder, System.schedule '0 35 \* \* \* ?', Report-Ordnerfreigabe.
- F1: Lead hat kein CountryCode-Feld, nur `Country` (String, Ländernamen).
- F13: Test-Org-Legacy 'USA' matcht NICHT (keine Varianten-Toleranz, ADR-2-Addendum); Fixtures in Prod-Form.

## Test-Klassen im Branch (Developer)

- SCRUM536CountryMappingTest (cm01–cm05) — AC1/AC4
- SCRUM536AbsenceSkipTest (as01–as05) — AC3
- SCRUM536RedistributionTest (rd01–rd05) — AC6/AC5(queue→user, ADR-3)
- SCRUM536FairDistributionFlsTest (fls01a/fls01b/fls02/fls03) — AC10
- 487-Tests adaptiert (ac01/ac02/ac10 erwarten Queue) — Regression
- E2E-Spec tests/e2e/SCRUM-536-\*.spec.ts: **existiert NICHT** (Design Komponente 10 verlangt ihn: AC4 Queue-Sicht, AC8 Report) → selbst schreiben.

## Plan

1. Org-Readbacks: Queue, Report, Config-Zeilen, PS-Assignments (SOQL).
2. Apex: 4× 536-Klassen + adaptierte 487-Klassen, RunSpecifiedTests gegen Test-Org, Ergebnis readback.
3. AC→Test-Mapping aus Quelltext der Klassen; Lücken markieren.
4. Org-Ebene: AC4 queue-eigener Lead (SOQL-Zählung), AC8 Report-Lauf (Zeilen zählen — NICHT nur SOQL).
5. E2E-Spec schreiben (AC4 Queue-Sicht + AC8 Report), Smoke first, dann Spec, HTML-Report.
6. Coverage-Tabelle (5 Spalten, Observed-Zahlen), Jira-Kommentar, Handoff DevOps oder zurück an Developer.

## Befunde (laufend)

### Apex-Run (eigener Lauf, 2026-12-17, Test-Org)

- Run `707WU00001b4mW7`, Start 07:37:07Z, **34/34 Passed, 0 Fail, 0 Skipped** (159 s):
  - SCRUM536CountryMappingTest 6/6, SCRUM536AbsenceSkipTest 5/5, SCRUM536RedistributionTest 5/5, SCRUM536FairDistributionFlsTest 4/4
  - Regression 487: SCRUM487OwnerDistributionTest 11/11, SCRUM487OwnerDistributionFlsTest 3/3

### Org-Readbacks (2026-12-17, selbst gemessen)

- Queue `SalesOps_Fallback` = 00GWU00000PS1pB2AT ✓ (1 Zeile); Report `SCRUM536_Lead_Fairness` = 00OWU00000SGxSD2A1 ✓
- PS-Assignments: 6 Zeilen — Config_Set/Config_Read/Trace_System je an devops-agent@cline.test + meerwais.osmani@… ✓
- Config-Zustand vorher: Regions 0, Fallback 0, Roster 2 (Region null), Absence 2 (beide Fenster VORBEI: 31.10.–20.11. bzw. 2.11.–12.11. → niemand abwesend)
- Leads total 71; Distributed=true + diesem Monat: **0** → Report ohne Fixtures = 0 Zeilen = UNTESTED (PO-Regel)
- `DiscountApprovalManager__c.Region__c` = **Lookup auf SalesRegionAssignment\_\_c** (nicht Text!); Rep**c/Manager**c = Lookup(User); Rotation_Seq\_\_c = Double
- Lead-Pflichtfelder: LastName, Name, Company. Picklist Owner_Distribution\_\_c hat 'Country' + 'Reassigned_Deactivation' ✓ (11 Werte)

### Org-Ebene AC1/AC4/AC7 (CLI-Fixtures, Familie TEST536ORG-\*)

- Fixture: Region `TEST-SCRUM536-DACH` (a0EWU00000V1GSH2A3, Countries\_\_c='Germany, Austria, Switzerland'), Roster 2 Zeilen (devops seq1, meerwais seq2)
- **L1** (Germany, Insert bei LEEREM Roster): OwnerId=Queue, Reason `Region_Ohne_Eligible`, Region-Stempel gesetzt, Distributed=true → AC4: Lead nicht verloren, Grund zählbar
- **L2** (Italy): OwnerId=Queue, Reason `Ohne_Postalcode`, Region null → AC1-Fallthrough (unmapped Land → Queue)
- **L3/L4** (Germany, nach Roster): OwnerId=Meerwais (005WU000017tBhRYAU), Reason `Country`, Region `TEST-SCRUM536-DACH`, Distributed=true → **AC1 org-level: Country-Mapping wirkt, Pflege nur über Datenzeilen (AC7)**
- **Hand-Move L2 queue→user (ADR-3 Live-Beleg):** UPDATE OwnerId=devops → **success**; danach Distribution=`Hand`, Distributed=false, **Owner_Prev\_\_c bleibt null** (Typ-Guard hält — Queue-Vorgänger nicht im User-Lookup). Queue-Zählung 2→1. Die Ein-Way-Falle ist live geschlossen.
- Report-Grundzahl nach Fixtures: 3 (L1, L3, L4; L2 nach Hand-Move ausgeschlossen)
- Hinweis: L3 UND L4 gingen beide an Meerwais (pickLeastLoaded auf openCounts — Devops-User hatte mehr offene Leads; kein AC2-Verstoß, AC2-Szenario 3 Reps/9 Leads ist Apex-Deckung)

### E2E

- Spec: tests/e2e/SCRUM-536-fair-lead-distribution.spec.ts (neu, Haus-Pattern SCRUM-529): AC8 Report-Total==SOQL-Zähler + Regions-Gruppierung, AC4 Queue-Lead auf Record-Page mit Owner 'SalesOps_Fallback', AC1 org-level SOQL. Eigene Fixture-Familie TEST536E2E-\* (sweep+seed beforeAll, sweep afterAll); Queue-/Report-Id dynamisch per SOQL.
- CLI-Muster-Falle (gemessen): `sf data create record --values` nimmt NUR EIN Argument mit LEER-getrennten Paaren; Werte mit Leerzeichen single-quoten ('Germany, Austria, Switzerland'). Getrennte --values-Args => exit 2 'Unexpected argument'.
- `sf data create/update record --json` liefert {status:0, result:{id, success}} — NICHT status:'success' auf top level.
- `sf data delete record` hat KEIN `--no-prompt` (CLI 2.150.6: 'Nonexistent flag') — ohne Flag, Non-TTY läuft durch.
- Lead-Record-Page (gemessen 2026-12-17): öffnet auf **Activity**; Highlight-Panel hat KEIN Owner-Feld (Title/Company/Phone/Email) → Owner erst auf **Details-Tab** (openDetailsTab Haus-Helper). Guidance-Dialog-Titel: 'Try the new Field Service Setup' (nicht fix → /Try the new/i).
- ListView `Regions` auf SalesRegionAssignment**c hat Spalten Region_Name**c + Postal_Areas**c + \*\*Countries**c\*\* (AC7: Pflege ohne IT über Liste).

### FINALE MESSWERTE (2026-12-17)

- **Apex-Run 707WU00001b4mW7: 34/34 Passed, 0 Fail, 0 Skipped** (159 s). Methoden:
  - CountryMappingTest 6/6: cm01_country_wins_over_postal, cm02_unknown_country_falls_back_to_postal, cm02b_benelux_country, cm03_country_collision_is_countable, cm04_nine_leads_three_each_two_runs, cm05_name_shaped_country_match
  - AbsenceSkipTest 5/5: as01_absent_rep_gets_zero, as02_open_window_means_absent, as03_future_window_not_absent, as04_past_window_not_absent, as05_all_absent_goes_to_queue
  - RedistributionTest 5/5: rd01_open_redistributed_closed_stay, rd02_active_hand_owner_untouched, rd03_no_eligible_goes_to_queue, rd04_unreadable_config_trace_only, rd05_queue_to_user_handmove_and_convert
  - FairDistributionFlsTest 4/4: fls01a_describe_without_grants (4× isAccessible=false), fls01b_describe_with_bundle, fls02_restricted_user_decides_nothing (Config_Zugang), fls03_bundle_holder_distributes_by_country
  - Regression 487: OwnerDistributionTest 11/11 (ac01–ac16), OwnerDistributionFlsTest 3/3 (ac17, incl. `seen.size()==0` für restricted User)
- **E2E finaler Lauf: 3/3 passed (66 s; JSON expected=3, unexpected=0, skipped=0, flaky=0):**
  - AC1: Lead TEST536E2E-DE Germany → Region TEST-SCRUM536-DACH, Reason Country, Owner=Roster-Rep (005WU000017tEKLYA2)
  - AC4: Queue-Lead 00QWU00000jUHKx2AO OwnerId=00GWU00000PS1pB2AT; Details-Tab-Snapshot zeigt 'SalesOps_Fallback'
  - AC8: SOQL-Zaehler=2, Report-Total=2 (stabil), Gruppierung 'TEST-SCRUM536-DACH' im Frame
- **AC9 org-level:** 71/71 Bestands-Leads Owner_Distribution**c=null, Owner_Change_On**c != null: 0, Reassigned_Deactivation: 0, Country: 0 → kein Bestands-Lead touchiert.
- **AC4 org-level (CLI-Beleg, Fixtures danach entfernt):** L1 Germany/leeres Roster → Queue, Reason Region_Ohne_Eligible; L2 Italy → Queue, Reason Ohne_Postalcode; Hand-Move L2 queue→devops-User: SUCCESS, Distribution='Hand', Distributed=false, Owner_Prev\_\_c=null (ADR-3-Guard hält live); Queue-Zählung 2→1.
- **Leak-Check nach allen Läufen:** TEST536E2E-Leads 0, TEST536ORG-Leads 0, Regions 0, Roster-mit-Region 0, Queue-Leads 0, Leads total 71 (= Basislinie).
- HTML-Report: wt-536/test-report/index.html (Kopie im Shared-Checkout test-report/, gitignored).

### Handoff-Offene Punkte (Design S1–S3, an DevOps — keine Defects)

- S1: Queue-Mitglieder (Sales Ops) in Test-Org + Prod pflegen (Queue selbst in Test-Org ✓ live)
- S2: `System.schedule('SCRUM-536 Lead Redistribution', '0 35 * * * ?', new LeadRedistributionScheduler())` — in Test-Org NOCH NICHT geplant (AC6-Batch Apex-belegt, Org-Scheduler fehlt); Slot-Kollisionscheck vorher
- S3: Report-Ordnerfreigabe für Sales Management (UI)
- Hinweis: Tester-Commits (Notizen + E2E-Spec) sind Test-Artefakte, keine Logik; Architekt-Abnahme galt Head 1cf6379. CI auf dem neuen End-Head muss vor dem Merge grün sein (Drift Gate ~28 min).
