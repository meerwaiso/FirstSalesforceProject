# SCRUM-537 Notizen (Tester-Agent)

## Ticket-Stand (gelesen 17.12.2026)
- Status: Testen, Assignee: tester-agent. PR #270, Branch feature/SCRUM-537-campaign-roi, Head 5fe34ed (= PR-Head, verifiziert).
- Worktree: ../wt-scrum537 (sibling des Checkouts). Shared Checkout liegt auf feature/SCRUM-424 mit SCRUM-365-Dateien — nicht anfassen.
- Architect APPROVED Runde 2 (Jira 24720 + PR-Review). Merge-Gate: Drift Gate rot = S4-Fall (Prod-Validate-User ohne Marketing-User-Haken) — DevOps-Schritt vor Merge, kein Test-Org-Defekt.

## ACs (PO, 8 Stück)
1. Kampagne zeigt: Leads sourced, Leads→Kunden, Won-Revenue (Primärquelle), Kosten, ROI
2. Nur Won-Deals zählen als Revenue
3. Deal-Status/Amount/Relink aktualisiert BEIDE betroffenen Kampagnen automatisch
4. Kosten-Update aktualisiert ROI + Over-Budget-Flag automatisch
5. Kosten > Budget: sichtbares Flag + Benachrichtigung an Owner
6. Report: alle Kampagnen des laufenden Jahres, ROI absteigend, Kosten- und Won-Revenue-Spalten
7. Go-Live: Bestandskampagnen zeigen sofort korrekte Zahlen
8. Marketing darf Kosten editieren; Sales sieht/ediert Budget/Kosten/ROI NICHT (Negativ-Test Pflicht)

## Tech-ACs aus Design
T1 FlsTest (runAs Negativ/Positiv) · T2 Rollup-Korrektheit inkl. T2g SYSTEM_MODE · T3 Notify nur beim Übergang · T4 Backfill-Idempotenz · T5 Report-E2E (Playwright, Fixtures nötig) · T6 Sales-UI-E2E

## Fakten aus den Tickets (Quellen: Kommentare 24717/24718/24720, PR-Review)
- CI Run 1182 (Head 7b7cf43≡5fe34ed): apex-gate 24/24 grün (NotifyTest 7, BackfillTest 5, ServiceTest 9, FlsTest 3), FLS-Gate grün, Coverage ≥75%.
- Go-Live-Read-back (Developer): 4 Bestandskampagnen 0/0/0; Kosten kopiert 25000/23500, 10000/11400, 50000/–, 10000/–; genau 1 over budget (GC Product Webinar 11400>10000); genau 1 Owner-Task (High); 2. Backfill-Lauf No-op.
- V537-Fixture-Kampagne: Id 701WU00002PY4bHYAT, StartDate 2026-01-15, Budget 10000, Kosten 8000, Won-Revenue 20000, ROI 150,0. Report 00OWU00000SHx0L2AT (Ordner Marketing) → Exec genau 1 Zeile (Architect gemessen).
- User Conference: Planned_Budget__c = 100000 (Korrektur aus Runde 1 — nicht 10000).
- Sales-UI-E2E: lizenz-blockiert (2/2 Lizenzen bei Admins; repb1/mgrb = SPU ohne Campaign-Lizenz, LICENSE_LIMIT_EXCEEDED). Apex-Nachweis = FlsTest (Pass). Architekt: Lücke im Report benennen, nicht überspringen.
- Ordner-Sharing: alle 9 Ordner Hidden. Org-Schritt (human/DevOps per UI-Dialog) + Tester-E2E-Check: Marketing-User öffnet Report aus UI; fehlt der Dialog-Schritt = Nachweis der Lücke (Report selbst ist API-verifiziert).
- E2E-Fixtures brauchen Marketing-Flag (UserPermissionsMarketingUser=true) auf dem Test-Org-Runner-User — Bestand laut Developer.
- 3 Trigger: LeadCampaignRollupTrigger, OpportunityCampaignRollupTrigger, CampaignOverBudgetTrigger (after insert+update).

## Testplan
1. npm run test:e2e:smoke (Session-Check)
2. Apex-Run runAs-scope: 4 Klassen selbst ausführen (RunSpecifiedTests)
3. SOQL-Read-backs: Kampagnen-Zahlen, Over-Budget, Owner-Task, PSA, Marketing-Flag, Report-Exec
4. Playwright-E2E: (a) Report aus UI öffnen — Zeile/Sortierung/Spalten, (b) Kampagnen-Record — 7 Felder sichtbar mit Werten, (c) Sales-UI-Negativ → erwartet lizenz-blockiert, Lücke dokumentieren
5. Coverage-Tabelle (5 Spalten, Observed = eigene Messung) → Handoff

## Meine Messwerte
(wird appendiert)