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
- (offen)## Befunde (Developer, 2026-12-08)
- Phase 1 Feld: deployt (Created Contact.Preferred_Contact_Language__c), Dry-run vorher NoTestRun ~1.4s.
- Phase 2 (PS+Layout+ListView): deployt. PS-Zuweisung via `sf org assign permset -n SCRUM515_PreferredContactLanguage -o Test-Org -b <user1> -b <user2>`.
- PSA-Read-back: PermissionSetAssignment hat KEINE Query-fähigen Relationship-Spalten (PermissionSet.DeveloperName → "No such column"). Funktioniert: `WHERE PermissionSetId IN (SELECT Id FROM PermissionSet WHERE Name='...')` → 2 Zeilen (devops-agent@cline.test, meerwais.osmani@…).
- fls-check.sh Contact Preferred_Contact_Language__c: Existenz ja (Picklist), Rechte via SCRUM515_PS read+edit, Zuweisung 2 Benutzer, Sichtbarkeit für CLI-User bestätigt. Zusatzbefund: PS `AncCrmIntegrationUser` grantet read=true edit=false, ist aber an NIEMAND zugewiesen → wirkungslos.
- AC4: `SELECT COUNT(Id) FROM Contact WHERE Preferred_Contact_Language__c != null` = **0** direkt nach Deploy (Soll-Zustand).
- Phase 3: Compile-Fehler `Schema.DescribeFieldResult.getRestricted()` existiert NICHT (177:87) → Assert raus, restricted wird behavioral über invalid_value_rejected() bewiesen. Danach: **12/12 Tests passing** (9 Semantik + 3 FLS), Deploy 22s.
- G1 Gate: Retrieve-Round-trip `ListView:Contact.AllContacts` → alle 5 Spalten in der Org, Custom-Feld-Spalte kommt ohne `Contact.`-Präfix zurück (`Preferred_Contact_Language__c`) + andere Element-Reihenfolge. Semantisch bestanden; Quelle bleibt in der validierten Präfix-Form (Notizen: unpräfixt = resolve-Fehler beim Deploy). UI-Check (G1 Schritt 2) in dieser Session nicht möglich (kein Browser/frontdoor) → belongs to Tester-E2E (AC3); falls UI die Metadaten-Spalte nicht zeigt → Route B.
- Test-Org-Queue-Regel hat zugesehen: alle Deploys/Probes mit NoTestRun bzw. RunSpecifiedTests, kein validate ohne Test-Level.
