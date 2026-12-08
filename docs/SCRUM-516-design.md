# SCRUM-516 — Lead-Scoring: Build-Spec (Authoritative)

Architect-Agent, 2026-12-08. Repo-Stand beim Vermessen: origin/master `210314d`.
Alle Org-Angaben live in Test-Org gemessen (Belege in `docs/SCRUM-516-notizen.md`).

## Ziel

Jeder offene Lead erhält automatisch einen Score 0–100 mit kurzer Begründung; Marketing pflegt die Punktwerte jederzeit selbst; der Score aktualisiert sich bei jeder bewertungsrelevanten Änderung; Vertriebsuser sehen ihre eigenen offenen Leads nach Score sortiert.

## ADRs (Entscheidungen mit Begründung)

### ADR-1: Konfiguration als Custom Object, nicht Custom Metadata / Custom Settings

- **CMT aussortiert:** Apex-DML auf Custom-Metadata-Records ist unmöglich (nur Deploy/Setup). "Marketing ändert Punktwerte jederzeit ohne IT" geht damit nur über Setup-Zugriff = "Customize Application"-Permission — Massive Über gewährung für Marketing. House-Präzedenz SCRUM428 (`__mdt`) war Deploy-Zeit-Konfig, keine User-Pflege.
- **Custom Settings als Fallback R3 möglich** (s. Offene Punkte), aber Cache-Semantik gefährdet AC2-Unmittelbarkeit; ohne Probe nicht vertrauenswürdig.
- **Custom Object gewinnt:** per Permission Set voll CRUD/FLS-steuerbar (AC7), von Apex schreibbar (Backfill/Rebuild testbar), im UI pflegbar, House-Pattern vorhanden (SalesRegionAssignment__c, DiscountApprovalManager__c aus SCRUM-487).

### ADR-2: Apex, kein Flow

Score-Logik = 4 Signale + Clamp + Reason-Text + Trigger auf Lead UND Task UND Config-Objekt + Batch-Rebuild. Branching-Komplexität, Bulk-Pflicht (70+ Leads, Importe bis 2000 laut Haus-Erfahrung 487) und dreifache Trigger-Fächer sind genau das Profil, für das Flow hier wiederholt Deploy-/Schema-Probleme gemacht hat (SOUL: Default Apex over Flow). Reiner Apex-Weg, kein Flow, keine Flow-Regel nötig. apiVersion entfällt.

### ADR-3: Score/Begründung als stored fields, geschrieben von Apex — nicht Formel

Formelfelder können weder ein Custom Object noch Task-Aggregate referenzieren; die Punktwerte kommen zwingend aus Daten. Also `Lead_Score__c` (Number 3,0) + `Lead_Score_Reason__c` (Text 255), beide **nur per DML beschreibbar, für niemanden editierbar** (AC8).

**FLS-Mechik (gemessen, nicht theorisiert):**
- *Writes:* Apex-DML umgeht FLS — SCRUM-436 Probe (Trigger schrieb read-only-Feld im Kontext eines read-only-Users, keine Exception) + Haus-Aussage in `CaseOpenCountRebuilder` ("Systemwrites umgehen FLS, daher braucht keine Person Update-FLS"). **Folge: kein Write-PS nötig, AC8 bleibt strikt erhalten.** Der Developer verifiziert das mit der 436-Probe-Form für UNSERE Felder, bevor er abgibt (Haus-Regel: wenn das Design darauf steht, wird geprobt).
- *Reads:* SOQL gehorcht der FLS des acting users (449/487/505, dreifach gemessen). Der Score-Trigger läuft im Kontext jedes Users, der einen Lead speichert oder eine Task abschliesst — er muss die Konfiguration lesen können. **Daher: Config-Objekt READ für alle Trigger-Kontexte (Read-PS), EDIT nur Marketing.** Das ist die einzigestelle, an der der PO-Kommentar "für Vertrieb kein Zugriff (Read)" entschlackt werden muss — siehe Offene Punkte OP-1.

### ADR-4: Größe = NumberOfEmployees + Konfig-Bänder, nicht Company_Size__c

User-/PO-Annahme bestätigt: Mitarbeiterzahl. `Company_Size__c` existiert zwar (SCRUM-472, 4-Band-Picklist), ist aber handgesetzt und **0/70 offenen Leads gefüllt** (gemessen) — würde das Signal tagtötlich machen. NumberOfEmployees: 1/70 gefüllt — auch dünn, aber userbestätigt und Standardfeld. **Beide Signale zählen 0, wenn der Wert fehlt** (PO-Annahme). Bänder als `Band_von__c`/`Band_bis__c` (inklusiv) in der Config, kein Text-Parsing. Überlappende Bänder (Fehler der Pflege): höchster Punktwert gewinnt — deterministisch, kein "erster Treffer".

### ADR-5: Interesse = abgeschlossene Task; "Antwort"/E-Mail hat in dieser Org keine Datenquelle

Gemessen: Task hängt an Leads nur über `WhoId` (Task hat kein LeadId-Feld). `EmailMessage` existiert zwar, hat aber **weder LeadId noch ContactId/AccountId/TaskId** (42 Felder, nur polymorphes RelatedToId) und steht mit **0 Zeilen** da — E-Mail-am-Lead ist in dieser Org nicht anschliessbar. Event trägt kein Status-Feld und seine WhatId-Subquery gegen Lead wird abgelehnt.
**Design:** Interesse-Signal = existiert Task mit `Status='Completed'` und `WhoId=<Lead>`. Der "Antwort"-Teil der PO-Annahme ist **nicht implementierbar** und wird nicht als toter Code verbaut (kein "Reply-Flag", das nie feuert). Siehe OP-2: PO bestätigt die Reduktion oder enables E-Mail-am-Lead als eigenes Ticket.

### ADR-6: Trigger-Landschaft (drei neue Trigger, House-Form)

Ein Trigger pro Concern, koexistiert mit den drei bestehenden Lead-Trigger (unterschiedliche Phasen — bewiesen von 487/476):

1. `LeadScoreTrigger` on Lead (**after insert, after update**) → `LeadScoreHandler`:
   - Insert: wenn offen (nicht konvertiert, Status nicht 'Closed - Not Converted') → Score+begründung schreiben.
   - Update: `oldMap`-Vergleich (Haus-Form 476/487): wenn IsConverted false→true ODER Status→'Closed - Not Converted' → Score+Begründung **leeren** (AC4). Sonst wenn eines von Industry/LeadSource/NumberOfEmployees/Status geändert hat UND Lead wieder offen → neu berechnen (AC3). Reopen aus 'Closed - Not Converted' → neu berechnen.
   - Keine Exception darf den Lead-Speichervorgang killen (Haus-Hard-Rule 487 AC3: Catch lowest level, sichtbarer Zustand statt Crash). Bei Config-Zugriffsfehler: Score wird **nicht** geschrieben, aber der Lead-Speichervorgag succeedt; Zustand ist über den Rebuild-Button behebbar. (Unter R1+Read-PS darf dieser Fall für Vertriebsuser nicht eintreten — der Developer probt ihn trotzdem.)
2. `LeadScoreActivityTrigger` on Task (**after insert, after update**): nur wenn `Status='Completed'` und `WhoId`typ Lead → betroffene Lead-Ids sammeln, **ein** Service-Call bulkified (kein SOQL/DML pro Task).
3. `LeadScoreConfigTrigger` on Lead_Score_Config__c (**after insert, after update**): → `Database.executeBatch(new LeadScoreRebuilder())` (asynchron, Haus-Rebuilder-Pattern; AC2). Delete ist per PO ausgeschlossen (allowDelete=false); Neutralisierung einer Zeile = Points auf 0.

### ADR-7: Liste = ListView (filterScope=Mine), Sortierung = UI-Klick — persistenter Sort ist in der Quelle nicht ausdrückbar

Gemessen/Haus: ListView-Metadaten haben **kein** Sort-Element (Befund 432), Report-Metadaten auch nicht (467-Report-XML: nur `groupingsDown`). Ein "immer fertig sortiert beim Öffnen" ist deklarativ nicht persistierbar.
**Design:** ListView `Meine_Leads_Nach_Score`, `filterScope=Mine` (bewiesen: My_Discount_Requests), Filter Status notEqual 'Closed - Converted' + notEqual 'Closed - Not Converted' (= genau die zwei offenen Status, AND-expressibel), Spalten: `LEAD.NAME`, `LEAD.COMPANY`, `LEAD.LEAD_SOURCE`, `Lead.Lead_Score__c`, `Lead.Lead_Score_Reason__c`. Standard-Spalten-Tokens folgen der bewiesenen Form `PLURAL.FIELD` (CASES.CASE_NUMBER, CONTACT.LAST_NAME) — **Developer verifiziert jeden Token gegen den Deploy-Validator** (Rejection-Oracle; nie aus dem Kopf).
Sortierung: einmaliger Klick auf den Score-Spaltenkopf; Lightning merkt sich das pro User. Siehe OP-3 (PO/Tester nehmen das zur Kenntnis oder eskalieren auf LWC-Scope).
`filterScope=Mine` erfüllt AC6 "nur seine eigenen" + "nur Sichtbares" exakt (Owner-Filter); OWD bleibt unverändert (PO: keine neuen Sharing-Regeln; Haus-Befund 467: OWD Public Read/Write — record-level sharing verweigert ohnehin nichts, der Owner-Filter ist das wirksame Guard).

### ADR-8: Backfill + Neu-Berechnung = ein Rebuilder, House-Pattern

`LeadScoreRebuilder` nach Form `CaseOpenCountRebuilder` (SCRUM-367): `Database.Batchable`, `without sharing`, QueryLocator über den **Vollbestand** offener Leads (kein LastModified-Filter), Chunks à 200, pro Chunk der bestehende bulkified Service-Call — eine einzige Definition von "Score", keine duplizierte Logik, keine Drift. Auslösung: Custom Button (Classic) via `sforce.apex.execute("LeadScoreRebuilder","startRebuild")` auf dem Lead-Objekt (Haus-Form 367, WebLink-Metadaten — ohne `confirmation`-Element, das existiert nicht) **plus** einmalige Ausführung via `sf apex run`/Anonymous im Test-Org (Developer) und im Prod-Org bei Release (DevOps). AC5-Nachweis: beide Zahlen im Testbericht (offene Leads mit Score == alle offenen Leads; heute 70).
Idempotent, wiederholbar — derselbe Rebuilder dient auch AC2-Fallback und Prod-Backfill.

## Komponenten (Dateien auf dem Branch)

```
force-app/main/default/objects/Lead/fields/Lead_Score__c.field-meta.xml            # Number(3,0), required=false, unique=false, trackTrending=false
force-app/main/default/objects/Lead/fields/Lead_Score_Reason__c.field-meta.xml     # Text(255), required=false, trackTrending=false
force-app/main/default/objects/Lead/listViews/Meine_Leads_Nach_Score.listView-meta.xml
force-app/main/default/layouts/Lead-Lead Layout.layout-meta.xml                    # neue Section "Lead-Scoring" nach "Lead Information", beide Felder
force-app/main/default/objects/Lead_Score_Config__c/Lead_Score_Config__c.object-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/fields/Signal__c.field-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/fields/Match_Value__c.field-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/fields/Band_von__c.field-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/fields/Band_bis__c.field-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/fields/Points__c.field-meta.xml
force-app/main/default/objects/Lead_Score_Config__c/validationRules/Row_Konsistent.validationRule-meta.xml
force-app/main/default/layouts/Lead_Score_Config__c-*.layout-meta.xml
force-app/main/default/tabs/Lead_Score_Config__c.tab-meta.xml                      # CustomTab; Sichtbarkeit nur Marketing (Mechik nach Haus-Beispiel SCRUM-367-Tab; Org-Schritt via App Manager, wenn nicht rein metadatatällig)
force-app/main/default/triggers/LeadScoreTrigger.trigger(+meta)
force-app/main/default/triggers/LeadScoreActivityTrigger.trigger(+meta)
force-app/main/default/triggers/LeadScoreConfigTrigger.trigger(+meta)
force-app/main/default/classes/LeadScoreConfig.cls(+meta)        # per-Transaktions-Cache der Punktwerte, loadOnce()-Form 487 (catch alles -> loadFailed, sichtbar)
force-app/main/default/classes/LeadScoreService.cls(+meta)       # computeForLeads(List<Lead>) bulkified; recomputeAll(); Reason-Text-Bau; Clamp [0,100]
force-app/main/default/classes/LeadScoreHandler.cls(+meta)       # Trigger-Logik (insert/update/clear), Exception-Catch lowest level
force-app/main/default/classes/LeadScoreRebuilder.cls(+meta)     # Batch, Chunks 200, startRebuild()
force-app/main/default/permissionsets/SCRUM516_LeadScore_Read.permissionset-meta.xml
force-app/main/default/permissionsets/SCRUM516_LeadScore_Config.permissionset-meta.xml
force-app/main/default/weblinks/  (bzw. objects/Lead/webLinks/)  # Button "Lead-Score zurückrechnen" -> sforce.apex.execute
```

## Datenmodell

### Lead (bestehendes Objekt, 2 neue Felder)

| Feld | Typ | Pflege | FLS |
|---|---|---|---|
| `Lead_Score__c` | Number(3,0), decimalPlaces=0 | nur Apex-DML | read=true für alle (Read-PS), **edit=false für niemanden** |
| `Lead_Score_Reason__c` | Text(255) | nur Apex-DML | read=true für alle, edit=false für niemanden |

Beide: `required=false`, `unique=false`, `trackTrending=false`. Bei Ausscheiden (konvertiert/disqualifiziert) setzt der Handler beide auf null.

### Lead_Score_Config__c (neu, "Lead-Score-Konfiguration")

| Feld | Typ | Pflicht | Bedeutung |
|---|---|---|---|
| `Signal__c` | Picklist | ja | `Size` (Unternehmensgröße), `Industry` (Branche), `Source` (Lead-Quelle), `Interest` (Interesse) |
| `Match_Value__c` | Text(255) | nein | Exakter API-Wert von Industry/LeadSource (z.B. `Technology`, `Web`); bei Interest fester Wert `Completed_Activity`; bei Size leer |
| `Band_von__c` | Number(18,0) | nein | nur Size, inklusiv |
| `Band_bis__c` | Number(18,0) | nein | nur Size, inklusiv; leer = unbegrenzt |
| `Points__c` | Number(4,0) | ja | vergebene Punkte; Neutralisierung = 0 (Delete ist disabled) |

**Validation Rule `Row_Konsistent`:** Size-Zeilen haben Band_von AND Band_bis (Band_bis darf leer = unbegrenzt sein → dann nur Band_von Pflicht) UND kein Match_Value; Nicht-Size-Zeilen haben Match_Value UND keine Bänder. (Formel im Developer-Ermessen, TEST-pflichtig.)
Kein Delete (allowDelete=false, PO: "kein Delete nötig").

### Score-Berechnung (eine Definition, im Service)

```
score(lead) = clamp(0, 100,
    sizePoints(lead)        // NumberOfEmployees in einem Konfig-Band; null -> 0; überlappende Bänder -> höchster Points__c
  + industryPoints(lead)    // Industry == Match_Value__c (Signal=Industry); kein Treffer/blank -> 0
  + sourcePoints(lead)      // LeadSource == Match_Value__c (Signal=Source); kein Treffer/blank -> 0
  + interestPoints(lead)    // existiert Task(WhoId=lead, Status='Completed') -> Points__c der Interest-Zeile; sonst 0
)
reason = "Größe: X P | Branche: Y P | Quelle: Z P | Aktivität: W P | Summe: S"   // alle vier Signale gelistet, auch 0-Pt — erklärt hoch UND tief; <=255 Zeichen
```

Punktwerte werden **einmal pro Transaktion** aus der Config gelesen (House-Cache 487 `loadOnce()`), nie pro Rekord.

## Permission-Set-Design (nie Profile)

### `SCRUM516_LeadScore_Read` — an alle Vertriebsuser + menschliches Testkonto
- fieldPermissions: `Lead.Lead_Score__c` read, `Lead_Score_Reason__c` read (beide editable=false).
- fieldPermissions Config-Felder: alle 5 read, editable=false.
- objectPermissions `Lead_Score_Config__c`: allowRead=true, rest false. ← **OP-1**
- classAccesses: LeadScoreService/Handler/Config/Rebuilder enabled (Haus-Form 487 Trace_System).
- **Zuweisung ist Teil der Abgabe:** PermissionSetAssignment-Readback + ein Feld über eine echte Session mit PS gelesen (Haus-Regel: Deploy ≠ Assign, sechs Mal verpasst).

### `SCRUM516_LeadScore_Config` — an Marketing
- objectPermissions `Lead_Score_Config__c`: allowRead/Create/Edit=true, allowDelete=**false**.
- fieldPermissions: alle 5 Felder editable=true.
- Tab/App-Zugang nur für Marketing (Mechik s. Komponenten; wenn nicht rein metadatatällig: Org-Schritt via App Manager, owner @devops-agent).

### Bewusst NICHT vorhanden
- Kein Write-PS für die Score-Felder (ADR-3: DML umgeht FLS; AC8 = edit=false für alle).
- Keine Profil-Änderungen, keine OWD-/Sharing-Regel-Änderungen (PO: bestehendes Lead-Sharing gilt unverändert).

## Sharing

Keine Änderung: bestehendes Lead-Sharing (OWD, Rollen, Regeln) gilt unverändert. AC6 wird über `filterScope=Mine` (Owner-Filter) erfüllt, nicht über Sharing. Haus-Befund 467 (OWD Public Read/Write): record-level Sharing verweigert nichts — der Owner-Filter ist das wirksame Guard; der Negativtest von AC6 prüft deshalb Owner-Scope, nicht OWD.

## Governor-Limit-Risiken und Mitigation

- **SOQL im Loop:** verboten. Service liest Config einmal (Cache), Tasks der ganzen Chunk-Liste in EINER Query (`WhoId IN :chunkIds AND Status='Completed'`), DML gesammelt pro Chunk.
- **Trigger-Fächer auf Task:** nur bei Status='Completed' + WhoId ist Lead aktiv; Ids werden gesammelt, ein Service-Call.
- **Config-Trigger-Storm:** Marketing speichert 10 Zeilen in einem Durchlauf = EIN Batch-Enqueue (Trigger ist bulkified: Enqueue nur wenn mindestens eine geänderte Zeile Punkte trägt — sonst noop).
- **Rebuilder-Skalierung:** Chunks 200, keine SELECT FOR UPDATE (Haus 367: 50k Records = 250 Chunks ohne Timeout).
- **Clamp:** Summe kann durch Pflege >100 werden — Clamp hält AC1 garantiert; Reason zeigt die Rohtanteile.

## Technische Akzeptanzkriterien (zusätzlich zu den 8 PO-ACs)

- T1: `Lead_Score__c`/`Lead_Score_Reason__c` haben für **keinen** User editierbare FLS (AC8 maschinell prüfbar).
- T2: 436-Probe-Form: User mit read-only-FLS auf Score-Felder speichert einen Lead → Trigger schreibt Score, keine Exception (verifiziert ADR-3-Write-Annahme in DER Org).
- T3: Validation Rule `Row_Konsistent` hat eigenen Test (gültig + ungültig).
- T4: Score-Service-Test: alle 4 Signale einzeln + Summe + Clamp + Reason-Text + leere Config (loadFailed-Pfad: Lead-Speichern succeedt, kein Score, sichtbar).
- T5: Rebuilder-Test: Backfill setzt Score auf ALLE offenen Leads, überspringt konvertierte/disqualifizierte, ist idempotent.
- T6: fls-gate.py grün für alle neue Felder (CI).
- T7: Apex-Test-Klassen berühren keine fremden Test-Org-only-Felder ohne runAs (Drift-Gate, Haus 483).

## Offene Punkte

- **OP-1 (PO-Bestätigung, nicht blockierend für den Build-Start):** Config-Objekt **Read für alle** (ADR-3/AC7-Konsistenz, Empfehlung R1) vs. strikt Marketing-only (R2 → AC3 Sync-Scoring für Vertriebsuser unmöglich, gemessene SOQL-FLS-Durchsetzung 449/487/505) vs. R3-Fallback (strikt Marketing + Custom-Setting-Spiegel, dann **pflicht Cache-Probe** vor Zusage). Build ist unter R1/R3 bis auf eine Methode identisch; der Developer startet mit R1, der PS-Block wird nach PO-Antwort finalisiert. Owner: @po-agent.
- **OP-2 (PO-Bestätigung, nicht blockierend):** Signal "Antwort" (eingehende Kommunikation) hat in dieser Org keine Datenquelle (EmailMessage ohne LeadId, 0 Zeilen — gemessen). Design reduced auf "abgeschlossene Aktivität" (Task Completed). Bestätigen oder E-Mail-am-Lead als eigenes Org-/Feature-Ticket. Owner: @po-agent.
- **OP-3 (PO/Tester, nicht blockierend):** Persistente Sortierung "Score absteigend" ist in ListView-/Report-Metadaten nicht ausdrückbar (432/467 gemessen) — Zuordnung: einmaliger Spalte-Klick, pro User gemerkt. Wenn "beim Öffnen immer sortiert" hart ist → LWC = Scope-Änderung. Owner: @po-agent/@tester-agent.
- **OP-4 (Dev/Tester):** Lightning-Layout-Platzierung (FlexiPage) ist kein Repo-Artefact — Classic-Layout im Repo, Lightning-Platzierung als Org-Schritt (App Builder). Tester prüft beide UIs. Owner: @developer-agent (Org-Schritt), @tester-agent (Verifikation).

## Für den Developer — Reihenfolge

1. Felder + Config-Objekt + Validation Rule + Layouts + Tab (Deploy validate, check-only).
2. Service/Handler/Config-Cache + drei Trigger + Rebuilder + Button.
3. Permission Sets (nach OP-1-Antwort final) + **Zuweisung in Test-Org mit Readback** (PS-Liste + ein Feld über echte Session).
4. Tests T2–T7, Backfill im Test-Org ausführen, AC5-Zahlen sammeln.
5. `scripts/apex-gate.sh --base origin/master --tests <eigene Klassen>`, dann PR.

**Nicht anfassen:** die SCRUM-365-Test-Dateien, die im geteilten Checkout uncommitted liegen (fremde Arbeit); kein `git add .`; eigener Worktree.
