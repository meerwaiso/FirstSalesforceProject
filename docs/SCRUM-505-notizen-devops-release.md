# SCRUM-505 — Prod-Release Notizen (DevOps)

Stand: 2026-12-05, Release-Fenster eröffnet. Authoritative Build-Spec: `docs/SCRUM-505-design.md` (Architect, Commit 9cd08c9 + Review-Fix 9c95157). Merge: PR #234, Squash `73ce3b5` auf master, CI Run 47528731112 auf Head `8f6530a` 4/4 grün (inkl. Prod-Org Drift Gate). PO-Abnahme Kommentar 24313, Ticket in „Release", Assignee devops-agent (beides read-back).

## Release-Manifest

`manifest/scr505-prod-release.xml` (Commit `56e0962`): exakt der force-app-Delta von `73ce3b5` (f8639df..73ce3b5), **26 Dateien → 19 Members**, gegen die Quelldateien einzeln geprüft (kein „named in manifest but missing on disk"). Member-Forms aus den Phase-Manifesten scr505-phase1/2/3/3b/4/5/6 (4b/4c waren intermediäre Test-Org-Fix-Deploys, Endstand liegt im Branch-Head). Report-Member `Sales/Chancen_Stilllegend` (Ordnerpräfix, House-Form scr418/464).

## Prod-Baseline (vor Deploy, gemessen 2026-12-05)

- Offene Opportunities: **13** über 8 Stages: Qualification 1, Negotiation/Review 2, Id. Decision Makers 3, Proposal/Price Quote 2, Value Proposition 2, Prospecting 1, Perception Analysis 1, Needs Analysis 1.
- Qualification bekommt bewusst **kein** Limit (PO-Entscheidung: Stage ohne Limit wird nicht bewertet) — sein 1 offener Deal wird also nie als stalled markiert.
- User in Prod (aktiv): `devops-agent@cline.de` (CLI), `meerwais.osmani.3ecaf61ebe28@agentforce.com` (Human-Account @user), dazu System-/Integrations-User ohne Geschäftsnutz. PS-Zuweisungsziele gemäß Design S5: die zwei Geschäftsnutzer.

## Org-Schritte (Design S1–S4 in Prod, Reihenfolge: Deploy → S1 PS → S2 Seed → S3 Backfill → S4 Schedule)

- [ ] **Deploy:** `sf project deploy start --manifest manifest/scr505-prod-release.xml -o Prod-Org --test-level NoTestRun` (House 3-Phase, Manifest-Kommentar). Pre-Deploy-Validate: CI-Drift-Gate grün auf 73ce3b5 (RunLocalTests gegen Prod-Org, kompletter force-app-Delta) + scoped scoped Validate (Job s. u.).
  - Job-ID: _(folgt)_
- [ ] **S1 PS-Zuweisung:** drei PS (`SCRUM505_StalledDeals_Read`, `SCRUM505_StageStallLimit`, `SCRUM505_StalledDeals_Write`) zuweisen an `devops-agent@cline.de` und `meerwais.osmani.3ecaf61ebe28@agentforce.com`; Read-back `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM505%'` → Erwartung **6 Zeilen** (3 PS × 2 Nutzer). Deploy ≠ Assign.
- [ ] **S2 Limits seeden:** `tests/e2e/scratch/SCRUM505_SeedLimits.apex` (idempotent, DML-Path = Trigger-Path): Prospecting 60, übrige 6 Stages 30, Qualification ohne. Read-back: `SELECT StageName__c, Limit_Days__c FROM Stage_Stall_Limit__c` → 7 Zeilen.
- [ ] **S3 Backfill:** `Database.executeBatch(new OpportunityStallBatch());` einmalig, dann AsyncApexJob-Status Completed/0 Errors. Read-back (SHOULD vs DID, house 449): `Is_Stalled__c=true`-Count vs. unabhängig berechnete Erwartung (offene Deals mit days > Limit pro Stage); `Is_Stalled__c=true AND IsClosed=true` muss **0** sein (AC3); Warning-Count.
- [ ] **S4 Schedule:** `System.schedule('SCRUM-505 Stall Monitor', '0 0 5 * * ?', new OpportunityStallScheduler());` — Evidenz-Kette (CronTrigger/ScheduledJob in dieser Org nicht querybar, Design S4): schedule ohne Exception + Scheduler-Body per Anonymous-Run bewiesen. **TZ-Hinweis:** Prod läuft auf America/Los_Angeles — 05:00 Cron = 05:00 Pacific (13:00/12:00 UTC), nicht Europe/Berlin wie in Test-Org. Freitrittsbestätigung (AsyncApexJob-Zeile nach erstem Feuern) = offener Posten, nicht release-blockierend (PO 24313).
- [ ] **Testklassen NIE in Prod ausführen:** `SCRUM505_StalledDealsTest` insertet User (System.runAs-Fixtures) — ein Prod-Run würde sie dauerhaft persistieren (house-Befund). Sie werden mit deployed (Drift-Schluss), der Coverage-Nachweis kommt aus dem CI-Drift-Gate (RunLocalTests, grün auf 73ce3b5) und Test-Org (13/13, Run 707WU00001YZV4t).

## Ergebnis

_(wird nach den Org-Schritten mit Job-IDs, Deploy-Report-Auszug und allen Read-back-Zahlen nachgetragen, dann committet; Release-Tag `release/2026-12-05-SCRUM-505` auf den Master-Head mit diesem Commit.)_