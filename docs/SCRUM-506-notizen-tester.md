# SCRUM-506 Notizen (Tester) — harterkämpfte Befunde

Zweigtabelle für den Tester; wird am Ticket-Ende mit committet.
Gemessen in Test-Org am 2026-12-05, Branch-Head `fd11725`.

## Org-Fakten (gemessen, nicht neu herleiten)

- CLI-Target-Org = Test-Org, User `devops-agent@cline.test`, Profil **System Administrator**.
  Meerwais (`meerwais.osmani@resourceful-bear-6f1u4j.com`) ist ebenfalls System Administrator.
  → E2E-Session läuft als SA; UI-Negativtest („Rep darf Regel nicht anlegen") ist im UI nicht
  möglich — deckt Apex-FLS-Klasse ab (F0–F4), House-Route (2 Lizenzen, beide admins).
- Regelrecord: **0** (S2 offen zum Teststart). DM-OCRs: **0**. Offene Opportunities: 104.
- Offene Deals >= Betrag (IsClosed=false AND Amount >= X): 50000→19, 100000→8, **250000→4**, 500000→1.
  Amount=null offen: 13. Top offene Beträge: 675000 (Needs Analysis), 270000×2, 250000, …
  → Testschwellwert **250000** gewählt: hält Report/Recompute-Klein (4 Bestand + Fixtures).
- Report `Chancen_Ohne_Decision_Maker` existiert: Id `00OWU00000S1rOj2AJ`.
- Feld-Labels (aus Metadaten): Config-Objekt „Decision-Maker-Regel", Felder „Schwellwert"
  (Currency, required), „Regel gilt ab Stage" (Picklist, 8 offene Stages, Default Negotiation/Review).
  Opportunity: „Hat Decision Maker" (Checkbox), „Decision Maker(s)" (Text), „Decision Maker fehlt" (Checkbox).
- Gate-Meldungswortlaut (OpportunityDecisionMakerTrigger.trigger:99): beginnt
  „Die Decision-Maker-Regel blockiert diesen Stagenwechsel:" … endet „…und den Stagenwechsel
  anschließend erneut ausführen." — E2E assertiert Bruchstücke („blockiert" + „Decision Maker"),
  nie das Volltext-Wording aus dem Kopf.
- Closed-Won-Beispiele mit Flags false/null bestätigt (United Oil SLA 120000 etc.) — AC10-Grundzustand.

## Apex-Test-Nachlauf (eigener Run, nicht die Developer-Reports)

- `sf apex run test -o Test-Org --test-level RunSpecifiedTests -t SCRUM506_DecisionMakerTest SCRUM506_DecisionMakerFlsTest -r json --json`
  gibt NUR die testRunId zurück (Exit 0, ~1 s) — Run läuft asynchron in der Org weiter.
  Ergebnis holen: `sf apex get test --test-run-id <id> -o Test-Org --json` → `result.summary`
  (outcome/passing/failing/testsRan) + `result.tests[]` (16 Zeilen).
- Run **707WU00001Yb6xo**: outcome **Passed**, 16/16, 0 failing, 0 skipped, 50.9 s,
  User devops-agent, 2026-12-05T17:08Z. (ApexTestResult-Zeilen erst nach Run-Ende querybar;
  AsyncApexJob showed Completed/0 Errors; ApexTestRunResult-Query mit Status-Feld fehlte.)
- Damit sind F0-Probe (System-Mode/Queueable) + F1–F4 (FLS Positiv/Negativ) + T1–T11 verifiziert.

## E2E-Plan und Constraints (House-Präzedenz 505, Spec-Kommentarzeilen 29–41)

- 505-Vorbild `tests/e2e/SCRUM-505-stalled-deals.spec.ts`: Report-Frame-Reader (477-Form),
  Details-Tab-Feldreader (fieldElement/readCheckbox), Edit-Stage-Flow (verifiziert auf
  Opportunity: `getByRole('button',{name:'Edit Stage',exact:true})` → `getByLabel('Stage',{exact:true}).nth(0)`
  → `lightning-base-combobox-item[data-value="…"]` → Save), used-File-Pattern, sessionUser()-Helper.
- playwright.config: workers=1, fullyParallel=false → Tests in einer Datei laufen sequenziell.
- Fixtures (vor Regel-Anlage seeden — Gate blockiert Insert in späte Stage erst MIT Regel):
  TEST-SCRUM-506-GATE (600000, Proposal/Price Quote, offen),
  TEST-SCRUM-506-BELOW (1000, Proposal/Price Quote, offen),
  TEST-SCRUM-506-CLOSE (300000, Proposal/Price Quote, offen),
  DM-Kontakt TEST-SCRUM-506-DM. Owner = Session-User (sf apex run als devops-agent).
- OCR-Verlinkung per Apex-DML statt UI: Trigger-Pfad identisch für API/UI-DML (505 gemessen,
  Spec-Zeile 40); Lookup-Sumpf im Record-UI (Memory: readonly combobox, kein role=option).
  Queueable-Hop bleibt live bewiesen: OCR-DML → Trigger → Job → Flags → UI-Polling.
- Regelrecord: ANLEGEN über UI als AC5-Positivpfad (SA-Session hat vollen Zugriff; PS-Gating
  negative Seite = Apex FLS). Singleton: vor Test-Start alten Regelrecord löschen (Sweep),
  sonst addError. Nach dem Test BLEIBEN (S2-Sollzustand: Regel aktiv in Test-Org).
- Nach Regel-Anlage: Missing=true erwartet == dynamisch berechnet (offen AND >= 250000 AND kein
  DM-OCR) — zum Zeitpunkt der Anlage: 4 Bestand + GATE + CLOSE = 6 (BELOW 1000 ausgenommen).
- AC9-Attribution: count(Has=true) muss immer == Anzahl Deals mit >=1 DM-OCR sein
  (nach DM-Link 1, nach DM-Löschung wieder 0) + Live-Kontrolle Missing>0 gegen null-Blindheit.
- Cleanup: afterAll löscht Fixtures (OCR → Opportunity → Contact, Kinder vor Eltern);
  Regelrecord bleibt. beforeAll sweeped alte FIXtures-Vorstände (Leak-Protection, Memory SCRUM-497).

## CLI-/Tool-Fakten (diese Session)

- `sf data query … GROUP BY Amount ORDER BY SUM(Amount)` → CLI-Fehler (KeyError result) —
  Verteilung stattdessen über COUNT()-Buckets gemessen (funktioniert, totalSize).
- AsyncApexJob-Id-Match per Präfix ok ('707WU00001Yb6xo' → '707WU00001Yb6xoYAB').
- `sf apex run -q "<code>"` → Fehler-JSON (KeyError result bei fehlgeschlagenem Call);
  house-weg ist `--file` (Spec-Helper apex() schreibt .e2e-run/apex506-<tag>.apex).
- `sf apex run --file` success-Check: result.success + result.exceptions[].message/stackTrace.

## Zweite Messrunde (nach Seed, alle eigenen Reads)

- S3-Backfill-Job 707WU00001YbDNQYA3: Completed, 0 Errors, 1/1 Items (eigener Read).
- Report-Artefakt `force-app/main/default/reports/Sales/Chancen_Ohne_Decision_Maker.report-meta.xml`:
  `<scope>team</scope>`, groupingsDown sortOrder Desc (eigener Read — AC8-Form).
- Nach Rule-Insert in EIGENER Transaktion: `DecisionMakerService.recomputeAllOpen()` →
  recomputed=**6**; Missing=true exakt auf: United Oil Refinery (270000), Grand Hotels (250000),
  United Oil Installations (270000), United Oil Plant Standby (675000), TEST-GATE (600000),
  TEST-CLOSE (300000). BELOW (1000) korrekt excluded. Alle Has=false, Names=null (0 DM-OCRs).
- **Cache-Befund härten:** Rule-Insert + Fixture-Insert in EINER Transaktion → Missing bleibt 0
  (loadRule cache'd null vor Rule-Existenz). Getrennte Transaktionen → 6. Über UI unerreichbar
  (Regel-Anlegen = eigene Transaktion). Nicht Defekt, aber im Seed + Spec-Kommentar dokumentiert.
- Rule-Record-Page rendert (kein Lightning-Record-Page → Classic-Layout): Inline-Edit-Buttons
  „Edit Schwellwert" / „Edit Regel gilt ab Stage" vorhanden (probe-verified) → AC5-UI-Test machbar.
- /lightning/o/Decision_Maker_Rule__c/list/view → Redirect auf Home (kein Tab) — UI-New-Form
  nicht erreichbar; 505-Präzedenz (Apex-DML-Seed) + UI-EDIT-Test decken AC5 ab.

## Coverage-Gerüst (Resultate trägt der Handoff-Kommentar)

| AC | Artefakt | Test | Observed | Result |
|---|---|---|---|---|
| AC1 | 3 Felder + Layout | Apex T4 + E2E AC1-Test (Hop+UI) | | |
| AC2 | Gate addError | Apex T1 + E2E AC2 (Meldungs-Dump) | | |
| AC3 | Grenzen | Apex T2 + E2E AC3 (below succeeds) | | |
| AC4 | DM → erlaubt | Apex T4 + E2E AC4 | | |
| AC5 | Config self-service | Apex T7/F3 + E2E AC5 (UI-Edit) + S2-Readback | | |
| AC6 | Removal-Markierung | Apex T6 + E2E AC6 | | |
| AC7 | Manager-Liste | E2E AC7/AC8-Report | | |
| AC8 | Sharing | Report-XML scope=team + E2E (viewer-truth) | | |
| AC9 | Backfill | Apex T9 + S3-Job + E2E Invariant | | |
| AC10 | Won/Lost | Apex T5 + E2E AC10 | | |
| FLS neg | 3 PS | Apex F0–F4 (16/16 Run 707WU00001Yb6xo) | | |

E2E-Voll-Lauf: f886911, Start 18:26, e2e-run.sh --all (Background proc_8a3023fa35fc).
Ergebnis Lauf 1: **7/9 grün** (AC1, AC2, AC3, AC4, AC6, AC9, AC10), 2 mechanische Fehler:

- **AC5 (Run 1+2):** (a) `getByLabel('Schwellwert')` = 0 — das Currency-Feld hat KEINE
  Label-Assoziation; Input heißt `input[name="Amount_Threshold__c"]` (Shadow-Root,
  Locator pierced sie; fill works, Wert unformatiert "250000"). House-Helper
  `startInlineEdit()` nutzlos hier. (b) `saveInlineEdit()` (record-page.ts) nutzt
  `locator.isVisible({timeout})` — ein **point-in-time-Check, der NICHT pollt**:
  direkt nach fill gab er false zurück, obwohl der Save-Button ~10 s später im
  Screenshot voll gerendert war (test-failed-1.png, Run 2). Fix: 505-Muster
  `expect(save).toBeVisible({timeout:15000})` + click — das pollt. Probe replayt:
  isVisible direkt nach fill = true (6 ms) — die Spec-Timing-Luck war andersrum.
  MERKWEISE: saveInlineEdit hat diesen Race für JEDE Nutzung — nicht nur hier.
- **AC7/AC8 (Run 1+2):** Test-Timeout 30 s (Default) — Report-Frame + Lazy-Grid
  brauchen mehr; Fix `test.setTimeout(240000)` (House: _probe502g 240 s, 417: 660 s).
  Caption-Wordlaut gemessen: `"AmountSorted by Amount, largest-to-smallestDescendingAMOUNT…"`
  — Sortierung DESCENDING korrekt, aber mein `includes('descending')` matchte das
  capitalized "Descending" nicht. Fix: `/largest-to-smallest|descending/i`.
  Total==truth und captions.length==4 hatten schon bestanden.
- **Probe-Falle:** Probe-Script mit alter Rule-Id → Redirect ohne Edit-Button
  (E2E-beforeAll hat die Rule gesweepet + neu angelegt: DMR-0004, neue Id).
  Ids zur Laufzeit queryen, nie aus der Erinnerung.

Re-Lauf der 2 Fixes: proc_349f5c5c15bf (Start nach Commit 202453b).
Ergebnis: **2/2 grün** (1m23s).

## finales Verdict

- **Voll-Lauf `--all` (Commit 202453b): 9/9 passed, 0 failed (2m41s)** — proc_17f66d0eba60,
  Log .e2e-run/logs/SCRUM-506-decision-maker-20261205-183855.log.
  Zweite vollständige Sequenz nach den Fixes → Flake-Double-Check erfüllt
  (Re-Lauf 2/2 + frischer Voll-Lauf 9/9).
- HTML-Report-Lauf (`npm run test:e2e -- <spec>`, config-Reporter → test-report/index.html):
  läuft nach dem Verdict (zweiter Durchlauf desselben Specs gegen Test-Org).
- CI auf 202453b (Run 47548914527): Apex-independent PASS, Lint PASS, README PASS,
  Smoke + Drift Gate pending zum Checkzeitpunkt; frühere Runs wurden durch Pushes
  gecancelt (erwartet). Final-Check nach dem Notizen-Push auf dem letzten Head.

## Ist-Werte aus dem 9/9-Lauf (Belege für die Coverage-Tabelle)

- AC5: baseline Missing=6 == open>=250000; UI-Edit auf 300000 → Missing=3 == erwartet(3);
  Revert → 6. (Recompute im Save transaction, ohne IT/Deploy.)
- AC2: Inline-Fehler am Stage-Feld: „Die Decision-Maker-Regel blockiert diesen Stagenwechsel:
  Die Chance liegt ab dem konfigurierten Schwellwert (250000.00) und die Regel gilt ab St…"
  (+ Lösungsteil); Stage blieb Proposal/Price Quote.
- AC1: nach OCR-Link: Has=true, Names="Max TEST-SCRUM-506-DM", Missing=false;
  UI rendert „Decision Maker(s) Max TEST-SCRUM-506-DM". Attribution 1==1 live.
- AC6: nach OCR-Löschung: Has=false, Missing=true, Stage=Negotiation/Review (kein Pushback).
- AC10: nach Won-Close: IsClosed=true, Has=false, Names=null, Missing=false.
- AC7/AC8: viewer-visible=1 vs org-wide=5 (scope=team ohne UserRole = eigene Deals —
  505-Präzedenz; die 4 Fremd-Deals sind unsichtbar = AC8-Nachweis durch Sharing);
  UI total=1; Gruppe "600.000,00 €(1)"; Caption "Sorted by Amount, largest-to-smallest
  Descending" + 3 Spalten (OPPORTUNITY_NAME/FULL_NAME/STAGE_NAME); keine Closed-Zeile.
- AC9: Has=true=0 == withDm=0; Kontrolle Missing=true=5 (>0).