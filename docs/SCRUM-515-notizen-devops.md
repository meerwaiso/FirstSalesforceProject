# SCRUM-515 — DevOps-Notizen (Prod-Release)

Ticket: SCRUM-515 „Bevorzugte Kontaktsprache am Kontakt erfassen und anzeigen"
Release-Fenster: 2026-12-08, Spalte Release, Assignee DevOps-Agent (beide Bedingungen erfüllt, read-back).

## Release-Diff (gemessen)

`git diff --name-only release/2026-12-08-SCRUM-513 origin/master -- force-app/` → 8 Dateien:

- objects/Contact/fields/Preferred_Contact_Language__c.field-meta.xml (CustomField am Standard-Objekt → qualifizierter Member)
- layouts/Contact-Contact Layout.layout-meta.xml
- objects/Contact/listViews/AllContacts.listView-meta.xml
- permissionsets/SCRUM515_PreferredContactLanguage.permissionset-meta.xml
- classes/SCRUM515PreferredContactLanguageTest.cls (+meta)
- classes/SCRUM515PreferredContactLanguageFlsTest.cls (+meta)

Bestehende Manifeste auf master (aus PR #246): scr515-phase1-fields, scr515-phase2-referencing, scr515-phase3-apextests (v67.0).
Neu in diesem Commit: manifest/scr515-prod-validate.xml = Validate-Manifest ohne ApexClass
(neue ApexClass kann ein Validate nie bestehen — Validate läuft immer Tests; NoTestRun gibt es nur bei `deploy start`).

## Prod-Org facts (gemessen 08.12.2026)

- Alias Prod-Org = devops-agent@cline.de (005g5000009C4M4AAK), Connected.
- User gesamt: 9 active. Einziger Endnutzer: meerwais.osmani.3ecaf61ebe28@agentforce.com (005g5000009C38DAAS, „Meerwais Osmani").
- PS-Zielset (House-Präzedenz 453/470 + Architect-Release-Hinweis): devops-agent@cline.de + meerwais.osmani.3ecaf61ebe28@agentforce.com → PSA-Readback erwartet 2 Zeilen.
- Testklassen sind org-agnostisch: User werden als <prefix>@x.invalid angelegt (FlsTest Zeile 33/36, gemessen per grep) — kein Self-Trip-Erwartet.

## Deploy-Reihenfolge (Design + Skill deploying-metadata)

1. Validate: manifest/scr515-prod-validate.xml, `-l RunRelevantTests`, -o Prod-Org → abort bei Failure.
2. Phase 1: Feld (scr515-phase1-fields), `deploy start --test-level NoTestRun`, -o Prod-Org EXPLIZIT.
3. Phase 2: PS + Layout + ListView (scr515-phase2-referencing), NoTestRun.
4. PS-Zuweisung: `sf org assign permset -n SCRUM515_PreferredContactLanguage -b <username> -o Prod-Org` (Flag ist --on-behalf-of, NICHT -u; -b nimmt Username, nicht Name).
5. Readback: PSA-Query (PermissionSet.Name LIKE 'SCRUM515%') + FeldeReadback durch Session mit PS.
6. Phase 3: Testklassen deploy (NoTestRun) DANN separater `sf apex run test -o Prod-Org -l RunSpecifiedTests -n <Klassen>`.
7. Tag: release/2026-12-08-SCRUM-515 zeigt auf den Release-Metadaten-Commit auf master (One-Shot-Push, nicht re-pointbar).

## Befunde

- (wird live befüllt)