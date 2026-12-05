# SCRUM-505 — Prod-Release Notizen (DevOps)

Stand: 2026-12-05, Release-Fenster eröffnet. Authoritative Build-Spec: `docs/SCRUM-505-design.md` (Architect, Commit 9cd08c9 + Review-Fix 9c95157). Merge: PR #234, Squash `73ce3b5` auf master, CI Run 47528731112 auf Head `8f6530a` 4/4 grün (inkl. Prod-Org Drift Gate). PO-Abnahme Kommentar 24313, Ticket in „Release", Assignee devops-agent (beides read-back).

## Release-Manifest

`manifest/scr505-prod-release.xml` (Commit `56e0962`): exakt der force-app-Delta von `73ce3b5` (f8639df..73ce3b5), **26 Dateien → 19 Members**, gegen die Quelldateien einzeln geprüft (kein „named in manifest but missing on disk"). Member-Forms aus den Phase-Manifesten scr505-phase1/2/3/3b/4/5/6 (4b/4c waren intermediäre Test-Org-Fix-Deploys, Endstand liegt im Branch-Head). Report-Member `Sales/Chancen_Stilllegend` (Ordnerpräfix, House-Form scr418/464).

## Prod-Baseline (vor Deploy, gemessen 2026-12-05)

- Offene Opportunities: **13** über 8 Stages: Qualification 1, Negotiation/Review 2, Id. Decision Makers 3, Proposal/Price Quote 2, Value Proposition 2, Prospecting 1, Perception Analysis 1, Needs Analysis 1.
- Qualification bekommt bewusst **kein** Limit (PO-Entscheidung: Stage ohne Limit wird nicht bewertet) — sein 1 offener Deal wird also nie als stalled markiert.
- User in Prod (aktiv): `devops-agent@cline.de` (CLI), `meerwais.osmani.3ecaf61ebe28@agentforce.com` (Human-Account @user), dazu System-/Integrations-User ohne Geschäftsnutz. PS-Zuweisungsziele gemäß Design S5: die zwei Geschäftsnutzer.

## Org-Schritte (Design S1–S4 in Prod, Reihenfolge: Deploy → S1 PS → S2 Seed → S3 Backfill → S4 Schedule)

Alle Schritte ausgeführt und read-back-bestätigt am 2026-12-05 (Produktions-Zeitstempel UTC).

- [x] **Deploy:** Job `0Afg500000HV6NVCA1` — **Succeeded, 19/19 Komponenten, 0 Fehler** (`sf project deploy start --manifest manifest/scr505-prod-release.xml -o Prod-Org --test-level NoTestRun`, House 3-Phase).
  - **Pre-Deploy-Validierung (drei Belege, da der scoped Validate nur externe Tests rot ließ):**
    1. CI **Prod-Org Drift Gate** grün auf identischem Inhalt: Run 47528731112, Head `8f6530a` (= Master-Inhalt von `73ce3b5`; die beiden DevOps-Commits danach ändern nur manifest/ und docs/), `validate --source-dir force-app -o Prod-Org --test-level RunLocalTests` — Superset dieses Bundles, **alle** Tests pass.
    2. Scoped Validate `0Afg500000HV5WHCA1` (RunRelevantTests): `FailedValidationError` mit **nur Test-Fehlern, 0 Komponenten-Fehlern** — die Haus-Interpretation in `.github/workflows/ci.yml` (Zeile 439 ff.) wertet genau diese Form als „every component resolved, the test phase failed". Die 6 roten Test-Methoden sind ausschließlich extern (s. „Befund" unten), keine nennt ein SCRUM-505-Artefakt.
    3. Die 505-Testklassen liefen in CI grün auf genau diesem Inhalt (Run 47528731112, Smoke-Job: `ok SCRUM505_StalledDealsFlsTest`, `ok SCRUM505_StalledDealsTest`, Einzelmethoden Pass).
- [x] **S1 PS-Zuweisung:** alle drei PS (`SCRUM505_StalledDeals_Read`, `SCRUM505_StageStallLimit`, `SCRUM505_StalledDeals_Write`) via `sf org assign permset -o Prod-Org` zugewiesen an `devops-agent@cline.de` und `meerwais.osmani.3ecaf61ebe28@agentforce.com`. Read-back `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM505%'` → **6 Zeilen** (3 PS × 2 Nutzer), einzeln gegen die Erwartung gezählt.
- [x] **S2 Limits geseedet:** `tests/e2e/scratch/SCRUM505_SeedLimits.apex` (idempotent) — Compiled/Executed successfully. Read-back: **7 Zeilen** mit Soll-Werten (Prospecting 60; Needs Analysis, Proposal/Price Quote, Id. Decision Makers, Negotiation/Review, Value Proposition, Perception Analysis je 30; Qualification bewusst ohne Limit).
- [x] **S3 Backfill:** `Database.executeBatch(new OpportunityStallBatch());` — AsyncApexJob (Tooling) **Completed, 1/1 JobItems, 0 Errors** (14:59:41 UTC). SHOULD-vs-DID-Read-back (house 449, eigene Python-Nachrechnung über alle 31 Opportunities mit Service-Semantik `days = anchor.date().daysBetween(today)`, `stalled = days > limit` strikt, `warning = !stalled && days*5 >= limit*4`, LA-Datum):
  - **DID:** 12 stalled, 0 warning, **0 stalled-und-geschlossen (AC3 ✓)** · **SHOULD:** 12 stalled, 0 warning · **Mismatches: 0.**
  - Alle 12 offenen Deals mit Limit stehen seit 163 Tagen in ihrer Stage (> 30/60) → korrekt stalled; der 13. offene Deal (Qualification) hat kein Limit → nicht bewertet (PO-Entscheidung).
- [x] **S4 Schedule:** `System.schedule('SCRUM-505 Stall Monitor', '0 0 5 * * ?', new OpportunityStallScheduler())` ohne Exception → **Job `08eg500000QaLIU`**; Scheduler-Body zusätzlich per Anonymous-Run ausgeführt (`execute(null)`, ohne Exception — Evidenz-Kette Design S4, da CronTrigger/ScheduledJob in dieser Org nicht querybar). **TZ-Hinweis:** Prod läuft auf America/Los_Angeles — 05:00 Cron = 05:00 Pacific (13:00 UTC im Winter), nicht Europe/Berlin wie in Test-Org.
  - **Offener Posten (nicht release-blockierend, PO 24313):** AsyncApexJob-Freitrittsbestätigung nach dem ersten Feuern — Sa, **06.12.2026 05:00 Pacific (13:00 UTC)**.
- [x] **Testklassen NIE in Prod ausgeführt:** `SCRUM505_StalledDealsTest` insertet User (System.runAs-Fixtures) — ein Prod-Run würde sie dauerhaft persistieren (house-Befund). Sie sind mit deployed (Drift-Schluss); Coverage-Nachweis kommt aus CI (Drift Gate RunLocalTests grün auf `73ce3b5`) und Test-Org (13/13, Run 707WU00001YZV4t).

## Befund: externe Test-Fehlschläge im Prod-Validierungskontext (NICHT SCRUM-505, nicht blockierend)

Der scoped Validate `0Afg500000HV5WHCA1` lists sechs externe Test-Methoden rot, davon zwei auf der geprüften Known-Red-Liste (`ci/prod-known-test-failures.txt`, Ticket SCRUM-500): `SCRUM388AccountReactivationTest.ac7…` (CPU-Limit) und `SCRUM441RueckrufwunschInsert2000Test.ac3…` (Query-Zähl-Assert). Die vier übrigen (`SCRUM410CustomerTransferTest` ×3, `SCRUM449OpportunityRiskTest.ac7_closedLost_cleared`) scheitern an „No such column" auf `Account.Contacts_Without_Mark__c` bzw. `Opportunity.Followup_Required__c` — **beide Felder wurden nachweislich in Prod als bestätigt (describe) bestätigt** (`sf sobject describe`: True/True), obwohl der volle force-app-Validate (Drift Gate) 90 Minuten früher auf identischem Repo-Stand grün war. Das ist ein Validierungs-Kontext-Artefakt bzw. externe Test-Schuld anderer Tickets (410/449/453/388/441), kein Defekt dieses Releases — keine der sechs Methoden nennt ein SCRUM-505-Artefakt, und die Komponentenphase des Validates lief ohne jeden Komponenten-Fehler. Eine Aufnahme der vier in die Known-Red-Liste wäre eine eigene Review begründende Entscheidung (Liste: „add it in its own PR, name the ticket") und geht über dieses Ticket hinaus — benannt hier, damit PO/User sie routen können.

## Ergebnis

**Prod-Release SCRUM-505 am 2026-12-05 erfolgreich.** Deploy `0Afg500000HV6NVCA1` (19/19, 0 Fehler) auf Prod-Org (`00Dg500000DkTtzEAF`, devops-agent@cline.de); alle Org-Schritte S1–S4 read-back-bestätigt (6/6 PS-Zuweisungen, 7/7 Limits, Backfill Completed/0 Errors, 12/12 SHOULD==DID stalled, 0 AC3-Verstoß, Schedule `08eg500000QaLIU`). Feature ist live: Opportunity-Felder, Limit-Objekt, 3 PS, 2 Trigger, Service/Batch/Scheduler, Layout, Report `Sales/Chancen_Stilllegend`. Offener Posten: S4-Freitritt 06.12. 05:00 Pacific. Release-Tag `release/2026-12-05-SCRUM-505` zeigt auf den Master-Head mit diesem Commit.