# SCRUM-516 Notizen (Tester)

Eigene Messwerte, damit Kompakterklärung sie nicht verliert. Org: Test-Org (00DWU00000oibVJ2AY), Alias `Test-Org`, Default-Org des CLIs = Test-Org (geprüft 2026-12-08).

## Org-Zustand (gemessen 2026-12-08, vor eigenem Lauf)

- Leads gesamt: 71. `IsConverted=false`: 70. Aber: **Status-basiert offen** (`Open - Not Contacted`, `Working - Contacted`) = **62**; alle 62 haben Score, 0 ohne.
- Die 8 Leads ohne Score haben Status `Closed - Converted` / `Closed - Not Converted` (teils IsConverted=false — Altbestand) → AC4-konform KEIN Score.
- **AC5-Nachweis: 62 == 62.** (Nicht IsConverted=70 nehmen — der zählt Closed-Status-Leads mit!)
- Config-Zeilen: 5 (Size 0-100→10, Size 101+→20, Industry Technology→15, Source Web→20, Interest Completed_Activity→25). Fixture-Score für (Technology, Web, 50 MA) = 10+15+20 = **45**.
- PSA: 4 Zeilen = 2 PS (SCRUM516_LeadScore_Read `0PS...YcoBY4AZ`, Config `0PS...YcoBZ4AZ`) × 2 User (devops-agent `005WU000017tEKLYA2`, Meerwais `005WU000017tBhRYAU`). Readback ✓.
- Feld-Labels (aus Feld-Meta): `Lead Score` (Lead_Score__c), `Lead Score Begruendung` (Lead_Score_Reason__c) — OHNE Umlaut im Label!
- ListView: `Meine_Leads_Nach_Score`, filterScope=Mine. Render-Pfad: `/lightning/o/Lead/list?filterName=Meine_Leads_Nach_Score`.
- Layout `Lead-Lead Layout`: beide Felder + customButton `Lead_Score_Rebuild` (Zeile 3, 94, 100).

## CLI-/Tool-Lektionen (dieses Ticket)

- `sf apex run test`: Flag `--json-dir` existiert NICHT (Error 2). Richtig: `--result-format json --wait 20` + stdout-Umleitung; Warnzeile kann vor dem JSON stehen → bei erstem `{` schneiden.
- `sf data query` braucht `--json`, sonst kein JSON auf stdout.
- `sf data create record -v`: Felder mit Leerwerten im Value (Status='Open - Not Contacted') → über `.apex`-Seed-Datei + `sf apex run -f` (Haus-Pattern scr504-seed.apex), nicht über -v.

## Test-Plan

- Apex (eigenes Run, RunSpecifiedTests): SCRUM516LeadScoreTest (12) + SCRUM516LeadScoreFlsTest (6) — Ergebnis siehe Jira-Kommentar.
- E2E `tests/e2e/SCRUM-516-lead-scoring.spec.ts`: AC1 (Score+Begründung auf Details), AC6 (ListView Mine, offener Fixture da, geschlossener nicht, Score-Spalte), AC8 (Edit-Modus: Score-Feld nicht editierbar). AC2/3/4/5/7 = Apex-Nachweis + Org-Zählungen.
- Fixtures: `TEST-SCRUM-516-SCORE` (Technology/Web/50MA → 45), `TEST-SCRUM-516-CLOSED` (Closed - Not Converted → kein Score, nicht in Liste). Cleanup in-spec (Leak pro Run vermeiden).