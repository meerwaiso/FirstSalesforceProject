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

## Ergebnisse (2026-12-08)

- **Apex: 22/22 PASS** (eigener Run, TestRunId 707WU00001ZE7QF, outcome Passed, 31,2 s; SCRUM516LeadScoreTest 17 + SCRUM516LeadScoreFlsTest 5).
- **E2E: 3/3 PASS** (48,7 s; `npm run test:e2e -- tests/e2e/SCRUM-516-lead-scoring.spec.ts`, Commit 87f287b, HTML-Report → Shared-Checkout `test-report/index-SCRUM-516.html`).
- AC5-Zahlen live im E2E-beforeAll: 63 offen / 63 mit Score / 0 geschlossen mit Score (62 = Org-Bestand ohne Fixtures).
- Cleanup verifiziert: 0 verbleibende TEST-SCRUM-516-Leads.

## AC8-Befund: Admin-Profil editiert Score-Feld (Beobachtung, kein Blocker)

- UI-Probe: im Edit-Modus ist `input[name="Lead_Score__c"]` sichtbar, editierbar; `fill('99')` + Save hat **persistiert** (Score 99, Reason blieb 45 — Inkonsistenz). Fixture danach per `LeadScoreRebuilder.startRebuild()` auf 45 repariert.
- Ursache (gemessen, Anonymous-Apex als CLI-User): `Lead_Score__c.getDescribe().isUpdateable() == true` für **System Administrator**. Neither PS grantet Edit (Read: editable=false; Config-PS: nur Config-Objekt). Also: Admin-Profil-Default-FLS auf Custom Fields — plattformweites Verhalten, gilt für JEDES Custom Field, nicht 516-spezifisch.
- AC8 wörtlich = "Vertriebsmitarbeiter kann nicht ändern" → bewiesen via Apex runAs (ac8_readPs_scoreReadableButNotEditable: readable=true, updateable=false). UI-Negativtest mit Einzel-Session nicht möglich (2/2 Lizenzen belegt, beide Admin — Skill 4c).
- Konsequenz für PO-Annahme "nur das System schreibt": gegen Admins nicht strikt erzwingbar ohne Profil-Edit (hausintern verboten). Als Beobachtung an PO/Architect rapportiert, kein Defect.

## ListView-/Sort-Probe-Befunde (Locator-Wissen)

- `th`-Elemente der Lightning-ListView haben **Höhe 0** (Label im Shadow-Root von `lightning-primitive-header-factory`); Klick muss auf das innere Factory-Element (`th[aria-label="Lead Score"] lightning-primitive-header-factory`, Box 74×32), danach `aria-sort` am th = ascending/descending.
- Default-Sort der Liste: Name ascending; Fixtures landen daher NICHT auf Seite 1 (46 Leads > 14 Zeilen). Nach Score-Descending ist 45 Maximum im User-Besitz (Org-Messung top=[45,20,0,...]) → Fixture = Zeile 1.
- Header-Text: "Select 46 items" == SOQL-Zählung (Status-basiert, Owner=Test-User) — der Zaehler ist die belastbare Größen-Aussage, Zeilen rendern max. ~14.
- Row-Form (ariaSnapshot): `row "Select Item N Choose a Row <Name> … Edit Lead Source <score> Edit Lead Score <reason> Edit Lead Score Begruendung Show Actions"`.

## Altbestand-Datenkomik (nicht 516-spezifisch)

- 7 Leads haben Status 'Closed - Converted'/'Closed - Not Converted' aber IsConverted=false (Created 2026-07-04). "Offen" muss statusbasiert gezählt werden, nicht IsConverted (70 vs 62 — der IsConverted-Zaehler hätte AC5-falsch gemessen).

## Offene Punkte / Übergabe

- CI auf Head 87f287b: Run 48134554278 (in_progress beim Notieren) — Ergebnis im Jira-Kommentar.
- `apex-gate.json` (untracked, vor Dev Einstieg vorhanden) + fremde M-Dateien (SCRUM-365/424) im Shared Checkout: nicht angefasst.