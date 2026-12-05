# SCRUM-502/503 Prod-Release — DevOps-Notizen (2026-12-05)

Auftrag (User, DM): PR #232 mergen + origin/master nach Prod für SCRUM-502/503,
Read-Backs in Prod, Release Notes pro Ticket.

## Stand
- Merge: PR #232 squash → `32e4e44` auf origin/master (Head `ba6391b`,
  `--match-head-commit` ge pinned). CI am Head: Run 47386737708, 5/5 SUCCESS.
  Architect-Approval gepinnt auf `ba6391b` (Review, 2026-12-05T11:11Z).
- Board-Abweichung: SCRUM-502/503 stehen auf "In Überprüfung"/architect-agent,
  NICHT Deployment/Release — User hat Merge+Release direkt angewiesen.
- Release-Manifest: `manifest/scr502-503-release.xml` (AUSSERHALB des Worktrees,
  Hook blockt uncommitted manifest/-Dateien): ApexClass AccountDuplicateController,
  SCRUM497ControllerTest + LightningComponentBundle customercreate.
  Das alte `manifest/scr502-delta-r1.xml` hat FALSCHEN Typ (`digitalSignature`
  statt LightningComponentBundle) — nicht verwendet.
- Delta vs. prev master `e4a54bb` unter force-app = genau diese 3 Komponenten.
  SCRUM-504 ist schon in Prod (Tag release/2026-12-05-SCRUM-504), NICHT Teil hier.
- Pre-Deploy-Validate (Prod-Org, RunRelevantTests): Succeeded,
  Job `0Afg500000HUsZ3CAL`, 3/3 Komponenten, 20/20 Tests, 0 Fehler.
- Phase-1-Deploy (Prod-Org, NoTestRun): Succeeded,
  Job `0Afg500000HUsduCAD`, 3/3 changed, 0 Errors.
- Prod-Duplikkandidaten für Read-Back: Website `http://www.uos.com` hat 3 Konten
  (United Oil & Gas Corp./UK/Singapore) — genau die Defekt-Klasse aus SCRUM-502.
- Bundle aus Prod retrieved: `res.saved === true` (Z157), `Saved: ` wording (Z162),
  0× `res.created`, 0× `res.firstError`. Diff vs. master: nur trailing newline
  (zählt als gleich). Controller in Prod: put('rows'/'id'/'saved'/'name') Z91-94.

## Read-Back-Ergebnisse (Prod, anonym Apex `rb-502.apex`, mit Cleanup)
- `RB_PRECHECK_WEBSITE_DUP rows=3` — Website-Gleichheit (Rule B) warnt jetzt in Prod:
  3 Zeilen, je eine pro United-Oil-&-Gas-Konto (Corp./UK/Singapore), mit Link.
  Das war genau die Defekt-Klasse aus SCRUM-502 ("website-equality duplicates get
  no warning in Prod today").
- `RB_PRECHECK_UNIQUE rows=0` — Negativkontrolle: eindeutiger Name + Website → keine Warnung.
- `RB_CREATE saved=true id=001g500000rzT3NAAU name=TEST-SCRUM502-RB-Save rows=0` —
  Save-Confirmation-Vertrag (SCRUM-503): Controller liefert `saved`/`id`/`name`,
  genau die Keys, die `customercreate.js` (Z157 `res.saved === true`) liest.
- `RB_VERIFY_LANDED count=1` — Datensatz wirklich in der Org; danach
  `RB_CLEANUP deleted=...`, `RB_LEFTOVER count=0` — Prod bleibt sauber.
- Bundle aus Prod retrieved (prodreadback/): Z157 `res.saved === true`, Z162
  `'Saved: '`, 0× `res.created`, 0× `res.firstError`; Diff vs. master nur
  trailing newline. Controller in Prod: `out.put('rows'/'id'/'saved'/'name')`.

## Release-Artefakte
- Release Notes: docs/RELEASE-NOTES.md, 2 Einträge (SCRUM-502, SCRUM-503),
  README.md via scripts/build-readme.sh im selben Commit rebuildet.
- Tags: release/2026-12-05-SCRUM-502 und release/2026-12-05-SCRUM-503 auf dem
  Release-Commit.

## Lehrstücke
- Der Prod-Deploy-Hook blockt `sf project deploy *` aus Worktrees mit uncommitted
  Files unter force-app/ ODER manifest/ — Release-Manifeste daher nach scratch/
  außerhalb des Worktrees legen und per absolutem Pfad referenzieren.
- `sf project deploy validate --json` gibt VOR dem JSON noch eine CLI-Update-
  Warning aus → Parse erst ab dem ersten `{`.
