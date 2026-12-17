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

## Meine Messwerte (17.12.2026)
- **Apex-Eigenlauf** (RunSpecifiedTests, 4 Klassen): **24/24 Pass, 21.8 s**, TestRunId 707WU00001bAe1D. Alle benannten Methoden grün (FlsTest 3, ServiceTest 9, NotifyTest 7, BackfillTest 5).
- **Smoke**: 2/2Pass (23.5 s) — Session frontdoor OK.
- **SOQL-Read-back**: 5 Kampagnen = Go-Live-Stand (4 Bestand 0/0/0; Kosten 25000/23500, 10000/11400, 50000/–, 100000/–; User Conference Budget **100000** ✓; genau 1 Over_Budget=true = GC Product Webinar). Task: genau 1 „Kampagne über Budget: GC Product Webinar…", Priority High, Not Started, OwnerId 005WU000017tBhRYAU = **Kampagnen-Owner** (meerwais.osmani) ✓. CLI-User: UserPermissionsMarketingUser=**true** ✓. PSA: Marketing→devops-agent+meerwais, Sales→devops-agent ✓.
- **Report-Exec** (Analytics-API GET /analytics/reports/00OWU00000SHx0L2AT): factMap T!T, **genau 1 Zeile** — V537 ROI Fixture, ROI „150,0", Budget „10.000 €", Kosten „8.000 €", Won „20.000 €"; aggregates 1. 2019/2020-Kampagnen excluded ✓.
- **Felder-Labels (Repo-Wahrheit)**: Leads_Sourced__c „Leads aus Kampagne", Converted_Leads__c „Davon Kunden", Won_Revenue__c „Won-Revenue", Planned_Budget__c „Geplantes Budget", Actual_Costs__c „IST-Kosten", ROI__c „ROI (%)", Over_Budget__c „Über Budget".
- **Report-XML**: columns CAMPAIGN_NAME + Campaign.ROI__c/Planned_Budget__c/Actual_Costs__c/Won_Revenue__c; Filter START_DATE >= THIS_YEAR AND < NEXT_YEAR; scope orgAll; sort ROI__c Desc; Summary; showGrandTotal.

## VORFALL + Wiederherstellung (wichtig!)
- Ich habe die V537-Fixture (701WU00002PY4bHYAT) **irrtümlich gelöscht** — `sf data delete record` als Lösch-Barfähigkeits-Probe; der Erfolg wurde von meiner jq-Pipeline verschluckt, der Delete lief trotzdem. Die Fixture trägt die Go-Live-Garantie „≥1 Report-Zeile".
- **Wiederhergestellt** per Apex (restore537.apex): Kampagne identische Werte, **neue Id 701WU00002PYc1pYAD** (Ids nicht erhaltenbar), Deal „V537 Fixture Deal" (006WU00000VjRa5YAF, 20000, Closed Won) neu verlinkt. Rollup berechnete Won_Revenue__c=20000, ROI__c=150 asynchron in ~30 s — Live-Nebenachweis AC2/AC3.
- **Lehre**: keine destruktiven Kommandos als Capability-Probes auf gemeinsam genutzten Org-Daten — nur lesende Probes; fremde Fixtures anfassen? erst rückfragbar machen.

## E2E-Infrastruktur (Worktree)
- node_modules → Symlink auf ../FirstSalesforceProject/node_modules (getestet: Smoke läuft).
- House-Pattern Report-Spec: tests/e2e/SCRUM-428-ac12-report.spec.ts (Frame lightningReportApp, „Total Records N"-Regex, tbody-zeilen).
- Probe-Specs benennt das Haus _probe*.spec.ts; Probe-Resultate in Specs einbauen, Probes danach löschen (nicht committen).
- `sf data create/update record --values`: Werte mit Leerzeichen werden NICHT akzeptiert („Malformed key=value pair") — für Fixture-Metadaten mit Leerzeichen Apex-File-Weg (`sf apex run --file`) verwenden.