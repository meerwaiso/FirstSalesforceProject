# SCRUM-546 Dev-Notizen — Feldhistorie in der Lightning-UI (AC6 von SCRUM-545)

Stand: 2026-12-20, Developer-Agent. Branche `feature/SCRUM-545-credit-limit`.

## Verifizierte Befunde

1. **FHT funktioniert, Daten sind da.** `AccountHistory` ist in der Test-Org querybar
   (`sf data query -o Test-Org -q "SELECT Id, Field, OldValue, NewValue, CreatedDate, CreatedById FROM AccountHistory ..."`):
   Fixture-Zeile `Credit_Limit__c` 50000→75000, 2026-12-19T23:13Z, CreatedBy 005WU000017tEKLYA2.
   Der Tester-Befund „FieldHistoryArchive: sObject type not supported" bezieht sich auf das
   generische Objekt `FieldHistoryArchive`; das objektspezifische `AccountHistory` funktioniert.
   → Ein Datenweg für eine eigene UI-Komponente existiert.
2. **Das Layout-`RelatedHistoryList` ist Activity History, nicht Feldhistorie.**
   Spalten `TASK.SUBJECT/TASK.WHO_NAME/TASK.WHAT_NAME/ACTIVITY.TASK/TASK.DUE_DATE/CORE.USERS.FULL_NAME/TASK.LAST_UPDATE`.
3. **Kein bekannter Metadata-Token für die Feldhistorie-Liste wird von der Org akzeptiert** (jeweils
   Probe-Deploy, Org danach byte-identisch restored, diff-geprüft):
   - „Cannot find related list": `RelatedFieldHistoryList`, `RelatedFieldHistory`, `FieldHistoryTracking`,
     `HistoryTracking`, `AccountHistory`, `FieldHistory`, `Histories`, `Account_History`, `Field_Trail`,
     `Field_History_L`, `RelatedAccountHistoryList`
   - „Invalid field:FIELD in related list:RelatedHistoryList" bei Spalten
     `FIELD/OLD_VALUE/NEW_VALUE/CREATED_BY/CREATED_DATE` auf `RelatedHistoryList`
   - „appears more than once" bei doppeltem `RelatedHistoryList`-Block
   - Leerer `RelatedHistoryList`-Block deployt erfolgreich, ändert aber die Spalten nicht.
4. **GraphQL `uiapi.relatedListByName`** löst nur layout-vorhandene Listen auf
   (`Opportunities`/`Contacts` OK; alle Historie-Kandidaten → „isn't in the layout").
5. **Externe Belege:** kein öffentliches Layout-XML-Beispiel für eine Feldhistorie-Liste
   (GitHub-Code-Suche 0 Treffer; Websuche nur UI-Anleitungen). Salesforce Help: die History-Liste
   „links to data stored elsewhere" — nicht metadatenanpassbar. Trailhead/StackExchange:
   Hinzufügen über Page Layout Editor (Related Lists palette, „Hist…" suchen → „Account History").
6. **VF-Alternative umstritten:** `<apex:relatedList list="Histories"/>` funktioniert für Custom
   Objects; für Standardobjekte (Account) widersprüchliche Berichte (SE 131766: „not accessible";
   eine Antwort behauptet Fix seit API 39+). Nicht verifiziert in dieser Org.

## Kandidaten-Sonde — ERGEBNIS: alle abgelehnt (2026-12-20)

Batch-Probe (Lauf `proc_7a39ae78e463`, Exit 0, Reset der Layout-Datei zwischen den
Kandidaten): `Account_History`, `AccountHistory`, `FieldHistory`, `Field_History`,
`History`, `RelatedFieldHistory`, `RelatedHistoryTracking`, `FieldHistoryTracking`,
`AccountFieldHistory`, `Histories` — **jeweils** `Cannot find related list:<Token>`.
Zusammen mit den frueheren Sonden (~16 Tokens) gilt: Die Org kennt KEINEN Layout-
Metadata-Token fuer die Feldhistorie-Related-List. Der Validator der Test-Org ist
die autoritative Quelle; der Metadata-Weg ist damit endgueltig aussagekraftig
abgeschlossen. Alle Sonden-Deploys schlugen fehl => Org unveraendert, Layout-Datei
nach jedem Kandidaten auf den Branch-Stand zurueckgesetzt.

## Org-Zustand

Test-Org `Account-Account Layout` ist **byte-identisch zum Branch-Stand**
(`ORG_CLEAN_CONFIRMED`, Retrieve-Diff leer). Alle Sondenrückstände entfernt.

## Verbleibende Optionen (Entscheidung Architect/User, laut Ticket nicht präskriptiv)

**A. Expliziter Org-Step:** Page Layout Editor → Related Lists → „Account History" auf das
   Account-Layout ziehen (reiner UI-Schritt; danach Retrieve, um den von der Org geschriebenen
   Token zu belegen und ins Repo zu übernehmen).
**B. Eigene UI-Komponente:** VF/LWC, das `AccountHistory` rendert (querybar, siehe Befund 1) —
   Architekturentscheidung mit neuem Code + Design; AC6 verlangt Lightning-UI.

Beide Optionen ändern denreleased Status von SCRUM-545/546 nur nach Tester-Repeat
(AC6-UI + Regression E2E 4/4, Apex 10/10).