# scripts/ — was hier liegt, und wer es aufruft

Hier liegen zwei verschiedene Dinge, und sie zu verwechseln kostet Zeit:
**Werkzeuge**, die man bei jedem Ticket wieder braucht, und **Einmal-Belege**,
die zu einem einzigen Ticket gehören. Diese Datei sagt, was was ist.

Bestandsaufnahme vom 21.09.2026.

## Werkzeuge — dauerhaft, bei jedem Ticket brauchbar

| Aufruf | Beantwortet | Wer ruft es |
|---|---|---|
| `scripts/fls-check.sh <Objekt> <Feld>` | „Warum sehe ich dieses Feld nicht?" — Existenz, Gewährung, Zuweisung in einem Befehl | Agent, von Hand |
| `scripts/apex-probe.sh "<apex>"` | „Gibt es diese Apex-Klasse/Signatur, und was liefert sie?" in ~5 s | Agent, von Hand |
| `npm run probe` (`scripts/probe-locators.js`) | echte Locators aus der laufenden Seite, statt sie zu raten | Agent, von Hand |
| `scripts/fls-gate.py --base <ref> --org <org>` | blockiert Felder ohne wirksame FLS | **CI**, `org`-Job |
| `scripts/untested-class-gate.py --base <ref>` | meldet neue Apex-Klassen, die keine Klasse und kein Trigger erwähnt (sicher 0 % Coverage, typisch: Scheduler) | `pre-push` |
| `scripts/agent-field-access.py` (`--check`, `--deploy Test-Org`) | erzeugt `Agent_Field_Access` aus allen Feldern des Repos, damit die Werkzeug-Benutzer jedes Feld sofort sehen; `--deploy` führt mit dem Stand der Org zusammen | Agent nach neuem Feld (die CI meldet es); **CI** prüft `--check`; `apex-gate.sh` ruft `--deploy` vor dem Testlauf |
| `git diff --name-only origin/master...HEAD -- force-app \| scripts/related-tests.py` | „Welche Testklassen gehören zu dem geänderten Apex?" — aus Nennung im Code und Git-Historie; Exit 1, wenn für eine Datei keine gefunden wird | `apex-gate.sh`, Stufe 1 |
| `scripts/ci-prod-validate.sh --org <org> …` | startet eine check-only Validation, remembers the job id, and cancels exactly that operation when the CI run is cancelled (`--cancel`) — a cancelled run never leaves a live validation in the org | **CI**, `org`-Job (Drift Gate + smoke) |
| `python3 scripts/release-deploy.py --org <org> --manifest a.xml [--manifest b.xml …]` | Release in einem Durchgang: alle Manifeste als ein Paket; ohne Apex direkt `NoTestRun`, mit Apex EINE Validierung mit den Testklassen des Pakets und Quick Deploy; danach Read-back (Komponentenzahl, Apex-Body gegen Repo). Prod nur von origin/master. Gemessen in Test-Org: Apex-Paket 538 in 5 min (60 Tests), Report-Paket in 1 s | **DevOps** beim Prod-Release |

Hintergrund zu den ersten beiden: Skill `salesforce-describe-first`, §4 und §10.

**Automatisch laufen nur `fls-gate.py` und `agent-field-access.py` (Prüfung in der CI, Deploy im Apex-Gate).** Alle anderen wirken ausschliesslich,
wenn jemand sie aufruft — deshalb stehen sie in `AGENTS.md`, das immer im
Kontext liegt, und nicht nur hier.

**Vor jedem Push: `.githooks/pre-push`.** Fuehrt `test-hygiene-gate.py` und `agent-field-access.py --check` gegen `origin/master` aus, also dieselben zwei Pruefungen wie der CI-Job "Apex tests independent of the org", ohne Org und in unter einer Sekunde. Ein Fund bricht den Push ab, bevor die CI rot wird. Aktiv ueber `git config core.hooksPath .githooks` (erledigt `npm install`); der Pfad ist relativ, jeder Worktree nimmt seine eigene Kopie. Die CI bleibt das Gate. Dazu kommen seit 25.12.2026 `fls-gate.py` ohne Org (nur Entwurfsluecke) und `untested-class-gate.py`; an diesen beiden Fehlern waren bei SCRUM-564 drei CI-Laeufe in Folge rot.

## Einmal-Belege — an ein Ticket gebunden, nicht wiederverwendbar

| Datei | Ticket | Was sie belegt |
|---|---|---|
| `ac4_live_check.py` | SCRUM-367 | AC4: Rebuild läuft, während parallel Fälle bearbeitet werden — keine langen Locks. Hartkodierter Projektpfad, nicht portabel. |
| `apex/scr386_backfill_email_norm.apex` | SCRUM-386 | einmaliger Backfill der E-Mail-Normalisierung |
| `soql/scr386_verify_backfill.soql` | SCRUM-386 | Read-back zum Backfill |
| `apex/hello.apex`, `soql/account.soql` | — | Beispiel-Schnipsel |

Diese Dateien werden **von niemandem aufgerufen** und sollen es auch nicht. Sie
sind Nachweis, dass eine Prüfung einmal stattgefunden hat. Wer ein ähnliches
Problem hat, liest sie als Vorlage — er führt sie nicht aus.

## Wenn Du hier etwas ablegst

Werkzeug oder Beleg? Ein Werkzeug bekommt einen Eintrag in der oberen Tabelle
**und** eine Zeile in `AGENTS.md`, sonst findet es niemand — genau das ist
`npm run probe` passiert: vorhanden seit August, in keinem SOUL und keinem Skill
genannt, und in der Zwischenzeit wurden 48 Sondierskripte von Hand gebaut.

Ein Beleg bekommt einen Eintrag in der unteren Tabelle mit seinem Ticket. Ohne
Ticket-Bezug ist er in einem halben Jahr nicht mehr einzuordnen.
