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
