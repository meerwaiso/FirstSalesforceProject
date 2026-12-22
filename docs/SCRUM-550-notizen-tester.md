# SCRUM-550 Notizen (Tester)

Hart erkämpfte Befunde — jede Zeile verifiziert, mit Fundstelle.

## Setup / Org-Fakten (gemessen 23.12.2026)
- Default-Org = Test-Org (devops-agent@cline.test), Instance resourceful-bear-6f1u4j-dev-ed.trailblaze.my.salesforce.com (`sf org display`).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-550, Branch feature/SCRUM-550-servicestunden-kontingente, HEAD c585545.
- node_modules im Worktree = Symlink auf Shared-Checkout (package.json-Dependencies identisch, nur prepare-Skript unterscheidet sich — diff gemessen).
- Alle 6 Objekte in Test-Org vorhanden (EntityDefinition-Query): Stundenblock__c, Zeitbuchung__c, Stundenverbrauch__c, Monatsabschluss__c, Feiertag__c, Kontingent_Config__c.
- Report vorhanden: SCRUM550_Monatsreport_Servicestunden (Report-Query DeveloperName LIKE 'SCRUM550%').
- PSA-Readback: 6 Einträge — 3x SCRUM550_{Agent,Teamleitung,Innendienst} je 005WU000017tBhRYAU (meerwais.osmani) + 005WU000017tEKLYA2 (devops-agent).
- Developer-Evidenz (Kommentar 24941): 25/25 Apex grün im Normal-Run (Engine 8, Notify 10, FLS 4, Migration 3); CI Run 51196020286 success auf Head c585545.

## Architect-Test-Scope (Kommentar 24942)
- E2E: AC8 (UI-Feldanzeige Account/Case), Buchungs-Erfassung, Überzug-Sichtbarkeit, Monatsabschluss-Close, AC10-Report-Exaktheit, AC12 Negativ-Zugriff.
- AC9-UU-Kanal: Stichprobe. Org-Steps S4/S5 verifizieren (Report-Tab-Sichtbarkeit, Lightning-Platzierung).
- S1/S3/S7 (Prod) bleiben DevOps/PO.

## Test-Plan (Coverage-Ziel)
- Apex-Regression: SCRUM550KontingentEngineTest + NotifyTest + FlsTest + MigrationTest selbst laufen lassen (RunSpecifiedTests) — AC1/2/3/4/6/7/9/11/12-Logik.
- E2E-Spec tests/e2e/SCRUM-550-kontingent.spec.ts: AC8 Feldanzeige (Details-Tab Account + Case), Buchung via UI -> Block-Rest sinkt (async Queueable -> poll), Überzug-Zeile sichtbar, Monatsabschluss-Close -> Buchung im geschlossenen Monat abgewiesen, AC10-Report-Totale vs SOQL.
- Fixtures: TEST-550-* Namen, Seed via Apex-File (sf apex run --file), Cleanup in Spec/Sweep (Memory: Specs die Org-Records anlegen leaken — Fixture-Namen sweepen und COUNT() nachmessen).
- Recalc ist ASYNC (Queueable) nach UI-Buchung: mind. Warten/pollen bevor Saldo-Änderung assertiert wird (Memory: >= 4 min bei Async-Side-Effects; Queueable i.d.R. schneller — erst pollen, dann eskalieren).

## Befunde
- (leer — wird fortlaufend ergänzt)