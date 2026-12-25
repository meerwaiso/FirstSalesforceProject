# Prod-Release-Buendel 25.12.2026 — Notizen (DevOps-Agent)

User-Auftrag "Release All" (25.12.2026). Queue: Status Release + Assignee devops-agent.

## Tickets im Buendel (Jira-Abfrage 25.12.)
- SCRUM-555 Referenzkunden (updated 24.12. 14:36)
- SCRUM-560 Besuchsinformation (updated 24.12. 14:36)
- SCRUM-561 Goodwill (updated 24.12. 20:21)
- SCRUM-562 Rahmenvertraege (updated 25.12. 10:09)
- SCRUM-563 tmpVar1-Fix FollowupMonitoringHandler (updated 25.12. 08:39)

## Worktree
/home/fino/.hermes/profiles/devops-agent/cache/scratch/rel-2026-12-25 @ detached origin/master 3d4b987
(3d4b987 = SCRUM-562 Merge #304; vorher fcfdb2e = 563 #305, e227213 = 561 #303)

## Manifeste
- Sauber kopiert (XML-Kommentare mit Doppelstrich entfernt — Originaldateien sind
  NICHT well-formed: z.B. scrum555-phase1-fields.xml Zeile 4) nach
  /home/fino/.hermes/profiles/devops-agent/cache/scratch/rel-manifests-clean/
- Uebersprungen: scrum555-phase6b-fix.xml (Member ProbeWS/ProbeWSShared/Probe555Share
  existieren NICHT in master — git ls-tree leer; Rest der Member ist in Phase 2/6 abgedeckt)
- Neu angelegt: scr563-prod-release.xml (FollowupMonitoringHandler, SCRUM459FollowupMonitorTest,
  SCRUM563DiagOldPatternTest — 563 hatte kein Manifest)
- MERGE-ERGEBNIS: 20 Manifeste -> 1 Paket, 150 Member, 13 Typen. Alle Member gegen Repo geprueft: vorhanden.
  Ausnahme CustomMetadata SCRUM562_WarnConfig__mdt.Standard (Record, keine Datei noetig).
- 16 Testklassen im Paket; KEINE aus ci/prod-known-test-failures.txt (dort nur 441Rueckruf ac3 + 536Absence as03).

## Org-Fakten Prod (gemessen 25.12.)
- Prod-Org Alias = devops-agent@cline.de (00Dg500000DkTtzEAF)
- Menschlicher Prod-User: meerwais.osmani.3ecaf61ebe28@agentforce.com (Id 005g5000009C38DAAS)
- CLI-User: devops-agent@cline.de (Id 005g5000009C4M4AAK)
- PS-Zuweisung NACH Deploy: 12 PS (4x SCRUM555_*, SCRUM560_Besuchsinformation, 4x SCRUM561_*,
  2x SCRUM562_*, Agent_Field_Access ist bereits zugewiesen — pruefen) an beide User.
  House-Regel: Deploy != Assign. Read-back: SELECT Assignee.Username, PermissionSet.Name
  FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM55%' etc.

## Drift-Gate-Nachtlauf
- Run 51755350186 (schedule, master) startete 08:28 UTC, war 09:16 UTC noch in_progress.
  Letzte Laeufe 23./24.12: success. Rot -> Buendel trotzdem? Regel: "A red nightly drift
  gate blocks the next release until explained" — bei Start war der Lauf in_progress, nicht rot.
  Verdict nach Ende pruefen; falls rot: Ursache grepen (prod-validate-Artefakt).

## Ergebnis LAUF 2 (25.12. ~10:29-10:33 UTC)
- Validierung 0Afg500000I3GU5CAN (RunSpecifiedTests, 16 Klassen): Succeeded, 110/110 Tests, 0 Fehler (4 min)
- Quick Deploy 0Afg500000I3GU5CAN: Succeeded, 162/162 Komponenten
- Read-back: 41 ApexClass + 8 ApexTrigger Bodies identisch zum Repo; FERTIG nach 4.2 min
- PS-Zuweisung Prod: 11 PS (555x4, 560x1, 561x4, 562x2) an devops-agent@cline.de +
  meerwais.osmani.3ecaf61ebe28@agentforce.com; Read-back 22/22 PermissionSetAssignment-Zeilen.
  Agent_Field_Access war bereits beiden zugewiesen (Query 25.12.).
- Drift-Gate-Nachtlauf 51755350186: success (59 min) — vor Release gruen.
- RELEASE-NOTES-Eintrag 25.12.2026 + README via build-readme.sh im selben Commit;
  Tag release/2026-12-25-buendel auf 3d4b987.
- Danach je Ticket: Kommentar + Assignee po-agent + Status Erledigt (Transfer 41).

## Deploy
- LAUF 1 (09:17-09:28 UTC): Validierung 0Afg500000I3FY1CAN FAILED — einziger Fehler:
  Report Sales/SCRUM555_Nie_angefragte_Referenzkunden: "invalid report type".
  URSACHE: Report referenziert <reportType>SCRUM555_Referenzkonto__c</reportType>, aber
  Manifest scrum555-phase5-reports.xml fuehrte nur ReportType SCRUM555_Referenznutzung —
  Member SCRUM555_Referenzkonto fehlte (Datei existiert: reportTypes/SCRUM555_Referenzkonto.reportType-meta.xml).
  FIX: Member in Clean-Kopie ergaenzt. Uebrige Bundel-Reports geprueft: 560/561/562 +
  Referenznutzung_Quartal haben ihre ReportTypes im Manifest (gleicher __c-muster-Konvention).
- LAUF 2 gestartet ~10:35 UTC: gleiche 20 Manifeste (clean, jetzt mit Referenzkonto),
  Hintergrund-Session proc_d85c1c10cd72, notify_on_complete.
  Weg: EINE Validierung RunSpecifiedTests (16 Testklassen) + Quick Deploy + Read-back (Body-Vergleich).
  Achtung: concurrent Drift-Gate-Validierung in Prod -> WarteschlangeMoeglichkeit (ci-prod-validate.sh wartet).

## Nach Deploy (Checkliste)
1. Verdict + Deploy-Id + Tests + Read-back aus Logs
2. PS-Zuweisung Prod (11-12 PS an beide User), Read-back PermissionSetAssignment
3. Tag release/2026-12-25-buendel auf 3d4b987 (nicht archiv/, kein push --tags)
4. docs/RELEASE-NOTES.md Eintrag + README via scripts/build-readme.sh IMSELBEN Commit (CI-Gate!)
5. Pro Ticket: Kommentar (Deploy-Zusammenfassung, Release-Tag, Read-back) + Assignee po-agent
6. Raum-Meldung an User/PO
