# SCRUM-540 — Prod-Release-Notizen (DevOps-Agent, 19.12.2026)

## Deploy (`scripts/release-deploy.py`, kanonischer Erst-Lauf des Skripts)
- Gate gelesen vor Start: SCRUM-540 in Spalte **Release** + Assignee **devops-agent** (beide per jira_get_issue bestätigt).
- Manifest: `manifest/scr540-phase3-apextests.xml` (1 Member: ApexClass SCRUM536AbsenceSkipTest).
- Weg: EINE Validierung RunSpecifiedTests (Testklassen aus dem Paket) + Quick Deploy derselben Job-Id — Tests liefen nicht zweimal.
- Validierung + Quick Deploy: `0Afg500000HuxI9CAJ` — beide Succeeded, **Tests 5/5, Fehler 0**.
- Read-back des Skripts: 1/1 Komponenten deployt; ApexClass-Body in Prod == Repo-Datei (whitespace-normalisiert) → die in Kommentar 24769 gemessene Quellen-Drift (Prod = alte Version, md5 5449905a…, 13.488 Zeichen) ist geschlossen.
- Skript-Ausgabezeile (wörtlich in den Release-Bericht): **`FERTIG nach 1.9 min`**

## Manifest-Fix vorab (Commit `53f685d`)
- Der XML-Kommentar des Manifests enthielt `--test-level` / `--tests` — Doppelstriche sind innerhalb
  von XML-Kommentaren illegal (`ParseError: not well-formed, line 4, column 29`).
- `manifest/` liegt nicht im Pfad des CI-Drift-Gates; der Fehler fiel erst beim ersten echten
  Parser-Lauf auf (Dry-run von release-deploy.py). Fix = Kommentarzeile umformuliert, Member unberührt.

## Scope-Prüfung (force-app-Delta seit `release/2026-12-18-SCRUM-538-539`)
- Zwei Dateien: `SCRUM536AbsenceSkipTest.cls` (dieser Release) und `Agent_Field_Access.permissionset-meta.xml` (aus #275).
- `Agent_Field_Access` geprüft: Prod-Kopie **funktionell identisch** zum Repo-Stand — 354 Felder in beiden,
  Diff ohne Org-Normalisierung = 0 Zeilen, Feldsets identisch (Prod hat nur `<viewAllFields>false</viewAllFields>`-
  Zusätze und keinen Generated-Kommentar). **Kein Release-Bedarf**, keine Drift.

## Offene Punkte (nicht blockierend, PO/User)
- Known-red-Eintrag as03 in `ci/prod-known-test-failures.txt`: as03 ist in Prod grün — belegt durch
  Drift-Lauf `0Afg500000HuuXBCAZ` (Succeeded) und Validierung `0Afg500000HuxI9CAJ` (Tests 5/5).
  Die Stale-Notice („Known red test passes“) feuerte in beiden grünen Läufen nicht (gemessen) — der
  Eintrag bleibt stehen; seine Entfernung ist ein PO/User-Entscheid (Liste wird nicht auf eigene
  Autorität editiert, SCRUM-537-Lehre).
- RELEASE-NOTES-Eintrag: laut Kopf von `docs/RELEASE-NOTES.md` Sache des PO, sobald ein grünes
  Prod-Deploy gemeldet ist — hiermit gemeldet.
