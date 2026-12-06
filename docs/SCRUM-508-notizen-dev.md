# SCRUM-508 Notizen (Developer) — LWC-Platzierung

## Befunde (alle verifiziert, 2026-12-06)

1. **FlexiPages NIE unter `objects/<Obj>/…` ablegen.** SDR 2.150.6 kennt für
   CustomObject nur diese Child-Verzeichnisse (gemessen in
   metadataRegistry.json → types.customobject.children.directories):
   businessProcesses, compactLayouts, fieldSets, fields, indexes, listViews,
   recordTypes, sharingReasons, validationRules, webLinks.
   `flexiPages` (auch mit Großbuchstaben wie im Haus-Bestand
   objects/Account/flexiPages/) → `TypeInferenceError: Unexpected child
   metadata … for parent type [CustomObject]`.
   **Record Pages gehören ins Top-Level-Verzeichnis `flexipages/`** — dort
   bindet `<sobjectType>` die Seite ohnehin an das Objekt.
   (Der Haus-Fund `objects/Account/flexiPages/SCRUM504_LastContact` ist damit
   vermutlich nie aus dem Repo deploybar gewesen — passt zur Notiz dort
   „Aktivierung = Setup-UI-Zuweisung".)

2. **Description-Feld: 255-Zeichen-Limit auch bei FlexiPage** (und CustomTab
   und PermissionSet). Validate felgt `Value too long for field: Description
   maximum length is:255`.

3. **CustomTab kann direkt ein LWC tragen** (offizielle MetaDoku
   developer.salesforce.com/docs/platform/api-metadata/references/meta-types/
   metadata-customtab.html): Feld `lwcComponent`, alternativ `flexiPage`,
   `customObject` etc. — genau eines pro Tab. Für object tabs:
   `customObject=true` + fullName = Objektname (Haus-Muster tabs/*.tab-meta.xml).

4. **LWC-Tab-Voraussetzung:** `lightning__Tab` Target in der
   js-meta.xml. Beide SCRUM-507-LWCs hatten die Targets schon gesetzt
   (commissionFinanceOverview: Tab/AppPage/HomePage; commissionStatementActions:
   RecordPage) — keine LWC-Änderung nötig.

5. **Tab-Sichtbarkeit läuft über `tabSettings` in den Permission Sets**
   (Haus-Muster SCRUM367_OffenCasesRebuild): <tabSettings><tab>X</tab>
   <visibility>Visible</visibility></tabSettings>. Ohne Eintrag sieht der
   User den Tab auch im App Launcher nicht.

## Angelegt (Branch feature/SCRUM-508-lwc-placement, gestapelt auf 507-Branch)

- tabs/Commission_Statement__c.tab-meta.xml (Object-Tab, AC1-Navigation)
- tabs/Commission_Finance_Overview.tab-meta.xml (LWC-Tab → commissionFinanceOverview, AC11)
- flexipages/Commission_Statement_RecordPage.flexipage-meta.xml (RecordPage,
  sobjectType Commission_Statement__c, Template recordHomeTemplateDesktop,
  Region main mit commissionStatementActions — AC8/AC9-Buttons)
- tabSettings in allen fünf SCRUM507-PS (Statement-Tab: alle;
  Finance-Tab: Finance + Admin)
- manifest/scr508-placement.xml

## Org-Stand (Test-Org, zurückgelesen)

- Deploy 0AfWU00000diQmj0AE (Validate vorher: 0AfWU00000diQ0M0AU, 8/8 Tests).
- `sf org list metadata`: CustomTab Commission_Statement__c 01rWU00001aHYheYAG,
  CustomTab Commission_Finance_Overview 01rWU00001aHYhdYAG,
  FlexiPage Commission_Statement_RecordPage 0M0WU00000FMjtt0AD — alle vorhanden.
- actionOverrides-Deploy: Validate 0AfWU00000dibyH0AQ (8/8 Tests, 0 Failing),
  Deploy 0AfWU00000dic1V0AQ — Succeeded, 9/9 Komponenten, 0 Fehler.
- Readback (gemessen 2026-12-06): Objekt-Metadaten aus der Org retrieved;
  im Org-XML steht der Eintrag actionName=View,
  content=Commission_Statement_RecordPage, formFactor=Large,
  type=Flexipage, skipRecordTypeSelect=false — die System-Overrides
  View/Default und View/Small (type=Default) bleiben als Fallback stehen.
  Danach Repo-Datei per git checkout wiederhergestellt (Retrieve-Artefakte
  der Feld-Dateien und enable*-Flags NICHT committet).
- CLI-Quirk (verifiziert, CLI 2.150.6): `sf project retrieve start` mit
  `--output-dir <Unterzeichnis>` meldet „Nothing retrieved" und schreibt
  nichts (3× gemessen: CustomObject per -m, per Manifest, LWC per -m);
  Retrieve OHNE --output-dir (Projekt-Default force-app) funktioniert.
  DeployRequest ist nur via Tooling-API fragbar (`sf data query -t`),
  Spalte `Success` existiert nicht.

## House-Pattern: Record Page per METADATEN org-default aktivieren (2026-12-06, Architect-Anweisung)

Eine Lightning-Record-Page wird NICHT automatisch Org-Default, nur weil sie
deployt ist — aber sie braucht auch KEINEN manuellen Setup-UI-Schritt.
Aktivierung gehört in die Objekt-Metadaten:

- In `objects/<Obj>/<Obj>.object-meta.xml` einen `actionOverrides`-Eintrag:
  `<actionName>View</actionName>`, `<content>` = FlexiPage-API-Name,
  `<formFactor>Large</formFactor>`, `<skipRecordTypeSelect>false</skipRecordTypeSelect>`,
  `<type>Flexipage</type>`.
- Damit ist die Seite beim Oeffnen eines Records (Desktop) immer die
  Default-Seite — deployed mit dem normalsten Release aus master, identisch
  in Prod-Org, kein manueller Schritt, keine Org-only-Konfiguration
  (Drift-Gate-Historie SCRUM-315/384/386/390).
- Umgesetzt hier: objects/Commission_Statement__c →
  Commission_Statement_RecordPage (Commit folgt, Deploy 0AfWU00000di… s. u.).

## UI-Abnahme (Tester)

- Der fruehere Offene Punkt ("Record Page evtl. Setup-UI-Zuweisung") ist
  damit gegenstandslos: actionOverrides macht die Seite zum Org-Default.
  Zuruecklesen: Objekt-Metadaten aus der Org retrieve'n und den
  actionOverrides-Eintrag im XML pruefen (CLI-Readback unten).
- Tab-URLs fuer Playwright: /lightning/t/Commission_Finance_Overview und
  /lightning/t/Commission_Statement__c.