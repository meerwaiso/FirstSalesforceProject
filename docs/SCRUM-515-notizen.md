# SCRUM-515 Notizen — harterkämpfte Befunde (Architect)

Alle Werte gemessen am 2026-12-08, Worktree `wt-515`, Branch `feature/SCRUM-515-preferred-contact-language` von `origin/master` @ `765b14c`.

## Org-Zahlen (Test-Org `devops-agent@cline.test`, Prod-Org `devops-agent@cline.de`)
- Test-Org Kontakte gesamt: **696** (`SELECT COUNT(Id)`).
- `Languages__c` (String, **nur Org, nicht im Repo**, existiert in BEIDEN Orgs): `null`=679, `English`=16, `French, English`=1 → 17 befüllte Datensätze.
- Custom Fields auf Contact: Test-Org **21**, Prod-Org **14**, Repo (`origin/master`) **18**.
- `Preferred_Contact_Language__c`: **frei** in beiden Orgs + Repo (`search_files Language__c` in `force-app/` = 0 Treffer).
- Aktive User Test-Org mit Profil: `meerwais.osmani@…` (System Administrator), `devops-agent@cline.test` (System Administrator); Rest Integrations-/System-User.

## List-View-Spalten-Tokens (Probe: `sf project deploy start --dry-run --test-level NoTestRun -m ListView:Contact.AllContacts`, je 1 Token)
- **LÖST AUF (Succeeded):** `CONTACT.LAST_NAME`, `CONTACT.FIRST_NAME`, `CONTACT.EMAIL`, `CONTACT.TITLE`, `ACCOUNT.NAME`, `Contact.Preferred_Contact_Language__c` (nur wenn das Feld im selben Deploy liegt).
- **LÖST NICHT (Failed, Fehler „Could not resolve list view column"):** `CONTACT.NAME`, `CONTACT.PHONE`, `CONTACT.PHONE_NUMBER`, `CONTACT.MOBILE_PHONE`, `CONTACT.HOME_PHONE`, `CONTACT.OTHERPHONE`, `CONTACT.ASSISTANT_PHONE`, `CONTACT.PHONEFAX`, `CONTACT.PHONEALTERNATE`, `PHONE`, `CONTACT.ACCOUNTID`, `CONTACT.EMAILBounced`.
- Kuriosum: `CONTACT.PHONE2` löst auf, ist aber kein Contact-Feld → **nicht verwenden**.
- Konsequenz: **Keine Telefonspalte in Source darstellbar.**

## AllContacts-List-View
- Retrieve funktioniert: `sf project retrieve start --metadata "ListView:Contact.AllContacts" --target-org Test-Org` → `AllContacts.listView-meta.xml` mit nur `fullName`/`label`/`filterScope=Everything`, **kein `<columns>`-Element**.
- Tooling-API: `ListView` = `INVALID_TYPE` (v63.0 UND v59.0). UI-API `…/ui-api/list-view-ui-api/list-views` und `…/objects/Contact/list-views` = `NOT_FOUND`.
- Kombi-Deploy Feld + List View im selben Manifest: **Succeeded**; List View allein ohne Feld im Projekt: **Failed** → Deploy-Reihenfolge: Feld zuerst.
- Unicode-Wert `Français` im Picklist-`<fullName>`: Dry-Run **Succeeded**.

## Deploy-/Queue-Lektionen (User-Korrektur 2026-12-08)
- Test-Org = Developer Edition (Prod-Typ): `sf project deploy validate` OHNE `--test-level` = `RunLocalTests` = alle ~795 Tests → Jobs stapeln sich.
- `sf project deploy validate --test-level NoTestRun` wird vom CLI **abgelehnt** (erlaubt: RunAllTestsInOrg|RunLocalTests|RunSpecifiedTests|RunRelevantTests).
- Richtig für Metadata-only: `sf project deploy start --dry-run --test-level NoTestRun -m "<Type>:<Name>" --target-org Test-Org` → gemessen **1.31–1.45 s**, `Running Tests - Skipped`.
- Gestapelte Jobs storniert: `0AfWU00000dl8Gb0AI`, `0AfWU00000dl8Wj0AI`, `0AfWU00000dl8jd0AA` → `Successfully canceled`. Job-Ids: Kommandoausgabe oder `~/.sf/deploy-cache.json`.
- Skill-Notiz in `salesforce/deploying-metadata` geschrieben: architect-, developer-, devops-Profil (User-Auftrag).

## Präzedenz-Fakten (SCRUM-470, gleiches Objekt/Muster)
- `SCRUM470PreferredContactMethodFlsTest.cls` liegt auf master (Vorlage für FLS-Test-Form: runAs, negativ zuerst).
- `SCRUM470_TestObjectAccess` liegt **nicht** auf master (470 brauchte es nicht); Varianten `SCRUM442/451/464/467…` existieren.
- PS-Zuweisung 453+470: jeweils an `devops-agent` UND `Meerwais Osmani` (4 Zeilen gemesse… genau: 2 PS × 2 User).
- Org hat **4** Contact-Layouts; Repo trackt **1** (`Contact-Contact Layout`) — 470-⚠️-2 gilt unverändert.
- Layout-Abschnitt „Contact Information": zweite `layoutColumns`-Spalte enthält u. a. `Phone`, `Preferred_Contact_Method__c`, `ConsentDate__c`, `Rueckruf_Zeitfenster__c`.

## Werkzeuge/Aufrufe
- `sf api request rest` nimmt den Pfad **positional** (`sf api request rest --target-org X "/services/data/v63.0/…"`), nicht `--path`.
- `sf project deploy validate --manifest …` lieferte mehrfach `ComponentSetError: No source-backed components present in the package` trotz vorhandenem File → Ausweg: `-m "<Type>:<Name>"`.
