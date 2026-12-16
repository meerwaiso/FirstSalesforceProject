# SCRUM-533 — Notizen (Architect, 16.12.2026)

Hart erkämpfte Befunde für den nächsten Agenten. Nur Gemessenes, mit Weg.

## Enumeration — befolgte Wege (alle Befehle funktioniert)

- **Apex (deployed):** `sf data query -t -o <org> -q "SELECT Name, Body FROM ApexClass" --json` + Python-Grep mit **Wortgrenzen** `\bNewsletterConsent__c\b|\bConsentDate__c\b`. Test-Org 307 Klassen, Prod 304 — identische 6-Treffer-Menge (GoLive 7, GoLiveTest 9, 359Test 21, 359FlsTest 21, 453Test 10, 453Handler 1). Trigger 63/63: null.
- **Substring-Falle:** `ConsentDate__c` ist Teil von `MarketingConsentDate__c` (vorangestelltes `g`!) — `[^t]`-Pattern fängt das NICHT. Richtig: `(?<![A-Za-z_])ConsentDate__c` (grep -P) bzw. `\b`. Erster Repo-Grep hat deshalb ExpiryBatch/LogHandler/CRT/Report fälschlich als Treffer geführt.
- **Flows:** `SELECT COUNT() FROM FlowDefinition` → totalSize=1 ist die COUNT-Zeile, NICHT die Flow-Zahl! Record-Query `SELECT Id, Name FROM FlowDefinition` = 0 Records in beiden Orgs → explizit keine Flows.
- **Reports:** `Report:*`-Retrieve = **No-Op** (0 Komponenten, „Succeeded" — Wildcard nicht unterstützt, wie dokumentiert). Wetter: Analytics-Liste `GET /services/data/v62.0/analytics/reports` (liefert id+name) → Voll-GET je Report → JSON-Grep. Test 31/31 clean, Prod 25/25 clean. Parallelisierung (ThreadPool 6) passt Prod in <60 s; seriell brauchte Prod >600 s.
- **Dashboards:** `GET /analytics/dashboards` → 0 in beiden Orgs.
- **PS-FLS:** `sf project retrieve start -m "PermissionSet:*"` **funktioniert** (139 PS je Org) — im Gegensatz zu Report. Achtung `--output-dir force-app-prod`: Prod-Landung unter `force-app-prod/permissionsets/` (NICHT `force-app-prod/main/default/permissionsets/`) — erster Prod-Grep war deshalb ein False Negative (falscher Pfad, leere Ausgabe sah wie „keine Treffer" aus).
- **List Views:** `GET /ui-api/list-ui/Contact` → `{count, lists:[{apiName,id,label,listUiUrl}]}` — **keine Spalten/Filter**. `__Recent` ist System-List (id=null, Detail-GET → NOT_FOUND). Voll-GET einer echten List (`/Contact/AllContacts`) → `{eTag, info, records}` = Datensätze, keine Columns. Spalten-Ebene per CLI nicht ermittelbar → bounded Gap im Plan dokumentiert.
- **PSA:** `SELECT Assignee.Username, Assignee.Profile.Name FROM PermissionSetAssignment WHERE PermissionSet.Name='…'` (Standard-SOQL, kein -t).

## Funde

- **SCRUM314-Drift (Test-Org only):** `SCRUM314_ContractFields` granted dort FLS auf beide Legacy-Felder (readable=true, editable=false) — 41 Feldeinträge vs. **2** in der Repo-Kopie (`Contact.Friendly__c`, `Contact.Additional_Comment__c`) vs. Prod-Kopie clean (0 Zuweisungen, keine Consent-Einträge). Org-seitige Verbreiterung außerhalb des Repos. Chirurgie vor Feld-Löschung: Org-PS retrieve → 2 Entries raus → normaler Deploy. Repo-Kopie NICHT deployen (würde 39 Entries löschen).
- **453-Verdacht aus:** Handler-Referenz ist nur der AC-9-Kommentar („never read nor written"); 453Test ist Test-Consumer (Fixture + Survival-Assert + PS-Zuweisung). 454: keine Artefakte/Referenzen anywhere.
- **Export (Gate 2) ausgeführt:** `/home/fino/exports/SCRUM-533-legacy-consent-export-2026-12-16.csv`, SHA256 `abacf0b9bbfdebd95a2f364f9b59db753090a8272be135c3e87b43eca8f96665`, 4 Zeilen (A1 `003WU00001rHAK8YAO`, A2 `003WU00001rHOjdYAG`, B1 `003WU00001rHOlFYAW`, B2 `003WU00001rHOmrYAG`; alle ConsentDate 2026-06-30, Status null).
- **Deny-Regel `*destructiveChanges*`:** Agenten dürfen destruktive Deploys NICHT ausführen (Präzedenz `manifest/scr517-p5-drop-fields.xml`: „Der Agent ist dazu durch die Deny-Regel gesperrt"; Tooling-API-DELETE auf FieldDefinition zusätzlich blockiert: INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY + maskierte IDs 000…AAA). Löschung = USER führt aus (UI bevorzugt). Manifest-Datei darf nicht `destructiveChanges.xml` heißen (scr434-Präzedenz).
- **Flag-Verifikation 16.12.:** `sf project deploy start --help`: `--pre-destructive-changes` / `--post-destructive-changes` existieren; `-x` = package.xml (NICHT destructive!).
- **VR-Reibungsfreiheit:** `MarketingConsent_DatumUndQuellePflicht` feuert nur bei `ISpICKVAL(status,'Einwilligung_erteilt')` (Formel gelesen) → 4 Datensätze auf `Keine_Einwilligung` setzen braucht kein Datum/Quelle.
- **GoLive:** keine externen Caller (Repo-Grep Klassenname); eine-shot ausgeführt (Test 692/4, Prod 20/20 — 24654/24657).
- **Legacy-Zähler 16.12.:** Test-Org 4, Prod 0 (SOQL, beide Orgs).
- **Scratch:** `~/.hermes/profiles/architect-agent/cache/scratch/retire533-probe/` (Test-PS unter `force-app/main/default/permissionsets/`, Prod-PS unter `force-app-prod/permissionsets/`) — 24h-Prune, nicht dauerhaft.
- **Worktree:** `/home/fino/Desktop/SoftwareProjects/Salesforce/scr533-wt` auf `feature/SCRUM-533-legacy-retirement` (von origin/master `8332918`). Shared Checkout steht auf `feature/SCRUM-424-first-response` — nicht anfassen.
