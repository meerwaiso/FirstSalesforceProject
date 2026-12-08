# SCRUM-515 Developer-Notizen — harterkämpfte Befunde

Architekt-Notizen: docs/SCRUM-515-notizen.md (gleicher Branch). Hier nur Developer-Befunde.

## Org-Fakten (gemessen 2026-12-08)
- PS-Zieluser Test-Org (System Administrator, aktiv): `devops-agent@cline.test`, `meerwais.osmani@resourceful-bear-6f1u4j.com` (Query User WHERE IsActive AND Profile='System Administrator' — genau diese 2).
- Repo-ListView-Format (Kritische_Kontakte): columns ZUERST, dann filters/fullName/filterScope/label.
- Klassendatei apiVersion: 67.0, Status Active.
- PS-Format House (SCRUM470_ContactContactWay auf master): NUR fieldPermissions (Contact.X read+edit), KEINE objectPermissions — Description nennt explizit "Field rights only, no object CRUD (house convention SCRUM-421/430)". Design-Snippet zeigte objectPermissions, wies aber an "Format 1:1 von 470 übernehmen" → 470-Form gewinnt (AC5: Nutzer haben Contact-CRUD ohnehin schon).
- FLS-Test-Vorlage: SCRUM470PreferredContactMethodFlsTest.cls (Precondition Object-Access, negativ-first per describe, PSA-Insert vor Business-DML, alles fachliche unter runAs).

## Deploy-Plan (Design)
Phase 1 Feld → Phase 2 PS+Layout+ListView → PS-Zuweisung + Readback → Phase 3 Testklassen RunSpecifiedTests.
Probes NUR `sf project deploy start --dry-run --test-level NoTestRun -m ...` (Queue-Regel, ~1.4 s).

## Befunde (laufend)
- (offen)