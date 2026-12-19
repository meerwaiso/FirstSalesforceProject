# SCRUM-541 Notizen — harterkämpfte Befunde (Architect)

Alle Werte gemessen 2026-12-19. Worktree `../wt-541`, Branch `feature/SCRUM-541-method-column`
von `origin/master` @ `7abf1ca`.

## Org-Zahlen (read-only)
- Test-Org: 694 Kontakte gesamt; **3** mit `Preferred_Contact_Method__c != null`
  (Phone=1, Email=1, Letter=1 — Fixtures der 470-Session: 003WU00001ukzVxYAI Email,
  003WU00001ukzXZYAY Phone, 003WU00001ukzZBYAY Letter, IDs in docs/SCRUM-470-notizen-tester.md).
- Prod-Org: 20 Kontakte gesamt; **0** mit Wert (deckt PO-Read-back 22.11.).
- Feld-Existenz Test-Org: `SELECT Preferred_Contact_Method__c FROM Contact LIMIT 1` → null, exit 0.

## Repo (@ 7abf1ca)
- `AllContacts.listView-meta.xml` hat 5 Spalten inkl. `Contact.Preferred_Contact_Language__c` (515)
  → Delta = **+1 Zeile** `Contact.Preferred_Contact_Method__c`.
- Schwesterviews (Kritische_Kontakte, Letzter_Real_Kontakt, Letztes_Anliegen) nutzen Token-Form
  `Contact.<ApiName>` — Haus-Muster bestätigt.
- Feldfile `Preferred_Contact_Method__c.field-meta.xml` auf master (Picklist, required=false,
  value-Labels telefon/email/Letter).
- PS `SCRUM470_ContactContactWay` auf master (read+edit).

## Werkzeug-Befunde (heute)
- `EntityParticle` (Tooling): `TableEnumOrId` UND `NamespaceEnum` nicht selektierbar
  („No such column") — Feld-Existenz NICHT über EntityParticle prüfen; SOQL-Read-back ist Wahrheit.
- `sf data query` ohne `--output-file`/JSON-Parse: Ausgabe ist eine Tabelle, kein JSON
  (erster Probierversuch mit `json.load` scheiterte — Ausgabe nicht pipen, direkt lesen).

## Geerbte Messwerte (nicht neu gemessen, Quelle benannt)
- Retrieve von ListView wirft `<columns>` weg; Tooling `ListView` = INVALID_TYPE (515-Notizen).
- Custom-Feld-Token löst nur auf, wenn das Feld im selben/seriellen Deploy liegt (515-Notizen)
  → hier liegt das Feld bereits in beiden Orgs, Dry-Run-Gate trotzdem zuerst (ADR-3).
- Dry-Run check-only NoTestRun: 1,3–1,5 s (515-Notizen).
- List View rendert max. ~14 Zeilen, Fixtures landen nicht auf Seite 1 (515-Tester-Notizen).
- Test-Org-User: 2 aktive SysAdmins, kein eingeschränkter UI-Login-User (515-Notizen).
- 470 FLS-Oracle: kein profil-eigener Grant (`AncCrmIntegrationUser` read=niemand zugewiesen);
  PSA 470_PS: devops-agent + meerwais.osmani (470-Tester-Notizen).
- OWD Contact = Controlled by Parent (470-Tester-Notizen S4).

## Stand
- Design committed auf Branch (SHA im Jira-Kommentar), Push + Remote-Verify `git cat-file -e` vor
  jedem Zitieren. Story übergeben an developer-agent, Spalte „In Bearbeitung".
