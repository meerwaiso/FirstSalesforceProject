# SCRUM-540 Notizen (Architect, 19.12.2026)

Hart erkämpfte Befunde — nach jeder Verdichtung ZUERST diese Datei lesen.

## Verifiziert (Architect-Survey, origin/master @ 54c4220)

- **Mechanismus bestätigt:** einziger `Date.today()`-Read im Distributionspfad =
  `LeadOwnerDistributionConfig.cls:192`. Fixture rechnet im Test-Rumpf
  (validierender User), Trigger wertet unter `runAs(reps[0])` = Europe/Berlin
  (`SCRUM536AbsenceSkipTest.cls:53` TimeZoneSidKey). Doku: `Date.today()` =
  Datum in der Zeitzone des laufenden Users (Salesforce-Doku, verified via
  web search 19.12.). Roter Lauf 50401385747 / Validierung 0Afg500000HudT7CAJ:
  einziger Lauf, der Berliner Mitternacht (23:00 UTC) überquerte → Fixture-TZ
  hinter Berlin-TZ → as03-Start (=Fixture+1) für Trigger schon „heute" →
  2 statt 3 Owner, Zeile 262.
- **as04 spiegelbildlich fragil** (End = Fixture−1; Trigger-TZ hinter
  Fixture-TZ → Fenster zählt aktiv). Alle 5 Methoden verankern.
- **Hausmuster:** `SCRUM504LastContactTest.closerToday()` L76–84
  (gemessen 2026-12-05) + SCRUM-517 ADR-4 (511-Flake) — runAs-Anker für
  Grenz-Daten, bewiesenes Muster.
- **Distributionslogik spec-konform:** Config L198–202 (Start <= today,
  End >= today || null); Handler L86–105 (eligibleReps → Queue
  Region_Ohne_Eligible); Service L122–137. Keine Wochenend-/Wochentagslogik.
  AC4: Null Änderungen an den 5 Klassen.
- **Known-red-Liste:** `ci/prod-known-test-failures.txt`; Gate-Parser
  `ci.yml` L582–613, Format `<TestClass>.<method>  <ticket>  <reason>`,
  `split(None, 2)`. Stale-Notice „Known red test passes" kommt automatisch.
  Präzedenz: 424 ac7 → 490 (PR #214, Fix) → 492 (PR #222/93173f9, Removal).
  Aktiver Eintrag vorhanden: SCRUM441RueckrufwunschInsert2000Test.ac3… (SCRUM-500).
- **Drift Gate = RunLocalTests gegen Prod** (ci.yml L445, check-only) —
  gefixte Klasse läuft in der eigenen PR-Validierung.
- **Test-Klasse-Struktur:** setupUsers (Phase 1, User+PSA) → mkAbsence
  (Phase 2, runAs reps[0]) → setupConfigRows (Phase 3, runAs reps[0]) →
  insertLeads (runAs reps[0]). PS-Bundle: SCRUM487_Config_Set,
  SCRUM487_Config_Read, SCRUM487_Lead_Trace_Read, SCRUM487_Trace_System,
  SCRUM457_AbsenceRead, SCRUM457_AbsenceWrite (lookupPs assertet Deploy).
- **Trigger:** `LeadOwnerDistribution.trigger` (before insert →
  Handler.assignOnInsert; before update → markHandMove).

## Arbeitsumgebung

- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-540`,
  Branch `feature/SCRUM-540-tz-anchor` von origin/master (54c4220).
- Shared Checkout liegt auf `feature/SCRUM-424-first-response` mit
  fremden Modifikationen (SCRUM365-*-Test) — NICHT anfassen.

## Status

- [x] Diagnose geprüft (F1–F6), Design entschieden (ADR 1–7)
- [x] docs/SCRUM-540-design.md geschrieben
- [x] Commit 4307142 + Push + Remote-Verify (cat-file Exit 0, Branch feature/SCRUM-540-tz-anchor)
- [x] Jira-Kommentar 24765, zugewiesen an developer-agent, Spalte "In Bearbeitung" (Transition 21), Ping im Raum
## Developer (2026-12-19, Umsetzung)

- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-540,
  Branch feature/SCRUM-540-tz-anchor (Architect-Branch weiterverwendet —
  er traegt bereits Design-Dok + Notizen; ein Ticket = ein Branch).
- Aenderungen (Commit 2bff831):
  - SCRUM536AbsenceSkipTest.cls: Helper triggerToday() = Date.today() unter
    runAs(reps[0]) (Hausmuster 504 closerToday L76-84 verifiziert). Alle 5
    Fixture-Aufrufe umgestellt (as01 L225ff, as02, as03, as04, as05),
    Tagesoffsets unveraendert. Klassenheader: Determinismus-Begruendung.
  - ci/prod-known-test-failures.txt: Eintrag as03/SCRUM-540 angehaengt
    (exakte Form aus Design F5; Alt-Eintrag SCRUM-500 unangetastet).
  - manifest/scr540-phase3-apextests.xml: nur SCRUM536AbsenceSkipTest.
- Date.today()-Restgrep in der Klasse: nur noch Helper + Kommentare. OK.
- Deploy-Plan: validate RunSpecifiedTests --tests SCRUM536AbsenceSkipTest,
  dann deploy start (gleicher Scope). Default-Org = Test-Org
  (devops-agent@cline.test, trailblaze).
- O-1 (Extrem-TZ-Probe Pacific/Kiritimati): ENTSCHIEDEN — nicht mitgefahren.
  Der Anker macht Fixture und Trigger konstruktionsgleich (selbe runAs-TZ),
  eine Extrem-TZ wuerde nur den Test-Rumpf zeigen, nicht den Trigger.
  Nicht blockierend laut Design.
- O-3 (Manifest-Name): scr540-phase3-apextests.xml (Hausmuster 497/536).
