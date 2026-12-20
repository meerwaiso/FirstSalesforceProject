# SCRUM-546 Notizen (Architect) — harte Befunde, damit Überleben nach Kompression

## Ticket
- SCRUM-546 (Bug, Medium): FHT für Credit_Limit__c/Outstanding_Balance__c läuft, aber keine UI-Oberfläche. Tester-Befund 2026-12-19/20.
- Zugewiesen an architect-agent, Status "Zu erledigen" (Anforderungen). Design-Entscheidung war im Ticket explizit offengelassen ("Mechanismus-Entscheidung für Developer/Architect, nicht präskriptiv ... oder expliziten Org-Step mit Architect/User-Entscheidung").

## Messungen (eigene, alle Test-Org, 2026-12-20)
1. **AccountHistory ist querybar** (der Tester-forum-kollide Name war falsch — Tester hat FieldHistory/FieldHistoryArchive probiert, BEIDE "sObject type not supported"; richtig ist das `<Objekt>History`-Muster, dokumentiert im Field-Audit-Trail-Doku-Abschnitt):
   `sf data query -o Test-Org -q "SELECT Id, Field, OldValue, NewValue, CreatedDate, CreatedById FROM AccountHistory WHERE Field='Credit_Limit__c'"`
   → 1 Zeile: Credit_Limit__c, 50000→75000, 2026-12-19T23:13:26Z, CreatedById 005WU000017tEKLYA2 (= devops-agent, Tester-Fixture AAA-SCRUM545-HIST).
   **FHT funktioniert, Einträge inkl. wer/wann/alt/neu vorhanden und API-lesbar.**
2. **Layout-Token-Oracle** (check-only validate, Job 0AfWU00000e5Ais0AE + 7 Einzeljobs): Plattform validiert `<relatedList>`-Tokens strikt — Control "ZzzControlList546" → "Cannot find related list:ZzzControlList546". Kandidaten ALLE abgelehnt: Histories, AccountHistory, RelatedFieldHistoryList, FieldHistoryList, RelatedAccountHistoryList, History, RelatedHistoriesList.
   → **Es gibt keinen ratbaren Metadata-Token für die Field-History-Liste.** Doku (developer.salesforce.com Layout-Type): relatedList ist Freitext-String, keine Enumerierung; gh-search/Registry/Doku liefern keinen Treffer.
3. **Repo-Layout-Befund**: `Account-Account Layout.layout-meta.xml` (master) hat 8 relatedLists-Einträgen, darunter `RelatedHistoryList` + `RelatedActivityList` — BEIDE mit TASK.*-Feldern = Aktivitäts-History-Familie (sfdxtalk-Doku: RelatedActivityList = "Activity History related list"), NICHT die Field-History-Liste. LEX rendert 6/8 (Tester ariaSnapshot ×3): die beiden Aktivitäts-Listen rendern nicht (LEX zeigt Aktivitäten anders).
4. **record-ui API** enumeriert keine Related Lists (body-keys: eTag, layoutUserStates, layouts, objectInfos, records) — Render-Frage nur per Browser-Snapshot (Tester) oder nach Deploy.
5. **Haus-FlexiPages** (objects/Account/flexiPages/SCRUM504_LastContact, objects/User/.../BetreuungsuebergabePage) nutzen `relatedListContainer`-Komponenten — FlexiPages KÖNNEN Related ListsContainern tragen; aber Account hat Legacy-Layout → Haus-Regel 459/460: Layout ist der Hebel, FlexiPage würde es ersetzen; und die objects/*/flexiPages-Dateien sind strukturell defekt für Deploy (TypeInferenceError — blockiert gerade PR #291 Gate).
6. **SCRUM-531-Präzedenz** (eigenes Log-Objekt statt FHT): MarketingConsentLog__c, Parent-Feld `Contact__c` ist **Lookup** (nicht MasterDetail!), Contact-Layout hat KEINEN relatedList-Eintrag darauf → 531 hat die Log-Zeilen nie als Related List auf der Elternseite gerendert. Der bewiesene Render-Pfad für Related Lists auf Account ist 468: **MasterDetail**-Child-Feld (OpenOpportunityHistory__c.AccountId__c → "Offener Chancen-Verlauf" rendert live, bestätigt im Tester-Snapshot).
7. **Retention**: FHT-Daten werden nach ~18 Monaten automatisch gelöscht (Org-Setting, kein User-Schalter; SE/Doku-Konsens). 531-ADR-2 nannte das einen Grund gegen FHT. Für 546 (Kredit-Limit-Änderungen) ist 18 Monate akzeptabel — im Design vermerken, PO-Urteil falls nötig.
8. **New-MasterDetail-Propagation** (drittquelle, claudepluginhub): frische MD-Felder brauchen 15-30 min, bis sie als Related List im Layout referenzierbar sind → "Cannot find related list: Children"-Klasse Fehler. Relevant nur für Fallback B (531-Muster).

## Design-Entscheidung (ADR)
- **A: Hybrid Org-Step → Retrieve → Repo-Delta** (gewählt):
  1. USER-Step (einmalig, Test-Org): Classic-Layout-Editor → Account-Account Layout → Related Lists palette → "Account History" hinzufügen → speichern. (Dokumentierter Plattform-Weg: Winter'21-Known-Issue "Go to page layout and add field history related list"; SE-Antworten: Palette-Eintrag heißt "<Objekt> History".)
  2. Developer retrieved das Layout (`sf project retrieve start --metadata "Layout:Account-Account Layout"`), **extrahiert den echten Token/Shape** aus dem Org-Retrieval und commitet NUR das relatedLists-Delta in die master-basierte Repo-Datei (Haus-Regel: nie ein org-retrieved Layout komplett committen; Branch-Datei = master + Ticket-Delta).
  3. Damit ist der Eintrag repo-managed → Prod-Release reproduziert ihn über den normalen Deploy, kein zweiter Org-Step, kein Dauer-Drift.
  4. Verifikation: Tester prüft die Field-History-Related-List im UI (wer/wann/alt/neu-Spalten; Fixture-Limit-Wechsel) + AC6-Readback über `AccountHistory`-SOQL (querybar, Messung 1).
- **B (Fallback, nur wenn der Org-Step den Eintrag nicht in Metadata round-tript**: 531-Muster (eigenes Log-Objekt `Credit_History__c` mit MasterDetail-Account__c + Trigger + PS) — aber: dupliciert FHT, mehr Build-Aufwand, MasterDetail-Propagation-Risiko (Messung 8), und 468-showed Lookup rendert keine Zeilen. Nur aktivieren nach User-/PO-Entscheidung.
- **C (verworfen): Layout-Delta mit geratenem Token** — 8 Kandidaten abgelehnt (Messung 2), kein dokumentierter Token; unbewiesener Shape darf nicht an den Developer (Haus-Regel metadata-shape-oracle).
- **D (verworfen): App-Builder-Org-Step** — FlexiPage ersetzen das Legacy-Layout (Haus 459/460), objects/*/flexiPages sind deploy-strukturell defekt (TypeInferenceError), und Org-only ohne Repo-Delta = genau das Drift-Muster, für das das Prod-Drift-Gate existiert (AGENTS.md: 3 Prod-Releases gebrochen).

## Offene Punkte
- [ ] User-Step 1 (Test-Org) — bis dahin stockt die Umsetzung; Ticket bleibt bei Architect bis zum Step, dann Übergabe an Developer.
- [ ] FHT-Retention 18 Monate — implizit akzeptiert (Geschäftsziel nennt keinen Zeitraum); falls PO/länger will → Fallback B.
- [ ] Prod-Zeitpunkt: Repo-Delta fährt den Eintrag bei Release normal mit; kein separater Prod-Org-Step nötig (nur falls Delta den Token aus Test-Org nicht 1:1 trägt — Developer prüft im Drift Gate).

## Befehle (verifiziert)
- `sf data query -o Test-Org -q "SELECT ... FROM AccountHistory WHERE Field='Credit_Limit__c'"` → Zeilen (Messung 1)
- `sf data query -o Test-Org -q "SELECT Count() FROM FieldHistoryArchive"` → "sObject type not supported" (Bestäting Tester-Befund, falscher Name)
- Probe-Project: `~/.hermes/profiles/architect-agent/cache/scratch/probe546-token/` (probe546.sh = Ein-Kandidat-Oracle)
- `sf project deploy validate -o Test-Org --source-dir force-app --test-level RunRelevantTests --async --json` + `sf project deploy report -o Test-Org -i <id> --json`
