# SCRUM-509 — Architektur-Design: Discount Approvals (mehrstufig, konfigurierbar, delegierbar, eskalierend, append-only Historie)

Basis: origin/master @ 16ede85 (git fetch 2026-12-06). Org-Fakten unten gegen Test-Org gemessen (2026-12-06), Messkommandos im Dokument benannt.

## Ziel

Rabatte auf Opportunities laufen über eine Freigabe-Stufe (keine / Manager / Manager + Head of Sales), deren Schwellen Sales Ops ohne IT pflegt; Freigaben sind delegierbar (befristet), eskalieren nach 2 Werktagen, werden bei maßgeblichen Änderungen invalidiert, und jede Entscheidung landet in einer append-only Historie. Close-Won ist nur mit gültiger Freigabe möglich.

## Ausgangelage: SCRUM-445 wird erweitert, nicht ersetzt (ADR-1)

Auf origin/master existiert bereits die 445-Basis (Commit 2696e6c, released):

- Opportunity-Felder: `Discount_in_Pct__c` (Percent), `Discount_Approval__c` (Picklist Pending/Approved/Rejected), `Approval_Requested_On__c`, `Approved_Discount_Value__c`, `Approval_Decided_By__c`, `Approval_Decided_On__c`, `Rejection_Reason__c`, `Approval_Waiting_Days__c` (Formel)
- `DiscountApprovalManager__c` (CMOM: Rep__c → Manager__c) — **gemessen in 445: Rollen-Hierarchie nicht zur Manager-Ableitung nutzbar** (18 Standard-Rollen, ForecastUserId durchgängig null). Re-verified 2026-12-06: `SELECT Id,Name,DeveloperName,ParentRoleId FROM UserRole` → 18 Rollen, HierarchieSalesTeam→Director→VP NA Sales→SVP Sales&Marketing→CEO; **keine Rolle „Head of Sales"**.
- `DiscountApprovalTrigger` (before insert/update) + `DiscountApprovalHandler` (188 Zeilen, Threshold **hartkodiert 15 %**) + `DiscountApprovalNotification` (Queueable, FeedItem)
- ValRules `Discount_Hard_Cap_25` (statisch, bleibt) und `No_Won_Without_Approval` (15 % hartkodiert in der Formel)
- ListView `Discount_Approval_Waiting`, 7 Permission Sets `SCRUM445_*`

SCRUM-509 baut auf dieser Basis auf: gleiche Trigger-Kette, gleiche Felder auf der Opportunity, gleiches Benachrichtigungs-Muster. **Neu** sind: konfigurierbare Schwellen, zweite Freigabestufe, Anträge als eigener Datensatz, Vertretung, Eskalation, Historie.

## ADR-2: Apex, kein Flow (house rule + 445-Präzedenz)

Mehrstufiges Routing mit Delegation, Schedule-Eskalation (Werktagsarithmetik), Invalidierungs-Logik, Bulk-Verarbeitung und append-only Enforcement sind Code-Logik. Flows haben in diesem Repo wiederholt Deploy-/Schema-Probleme verursacht; kein Flow mit Logik ist deployed. Declarative Teile (Felder, PS, ListView) bleiben XML. Native Salesforce Approval Processes wurden geprüft und verworfen: Entry Criteria können keine konfigurierten Band-Schwellen lesen, „Mahnung nach 2 Werktagen dann Eskalation" braucht trotzdem Apex, und die Routing-Werte wären Org-Konfiguration statt Sales-Ops-pflegbarer Daten (AC4).

## ADR-3: Konfiguration als Custom Object, nicht Custom Metadata

Validation-Regeln und Formeln können weder Custom Metadata noch Custom Settings referenzieren → der Close-Won-Gate muss ohnehin Apex lesen. Ein **Custom Object** (`Discount_Approval_Config__c` + `Discount_Policy_Band__c`) gibt es darüber hinaus: CRUD/FLS vollständig über Permission Sets (house rule: nie Profile), Pflege im App-UI durch Sales Ops (kein „Customize Application" nötig, keine Setup-Rechte), Und damit für Reps/Manager lesbar transparent (AC4/AC10). CMDT wäre hier nicht FLS-granular vergebbar und Setzen requires Customize Application (Profile-Ebene) — verworfen.

## ADR-4: Historie = eigenes append-only Object, keine Standard-Feldhistorie (PO-Frage, beantwortet)

Field History Tracking bildet AC11 **nicht** ab: Es zeichnet Feldänderungen auf, nicht Entscheidungs-Aktionen (Approved/Rejected/Reminded/Escalated/Invalidated) mit Kommentar, Stufe und Akteur, und setzt keine Approver-Entity voraus. Design: `Discount_Approval_Entry__c`, Append-only durch **doppelte** Erzwingung:

1. FLS: kein Permission Set erhält Edit/Delete auf dem Objekt (nur Read bzw. viewAllRecords für Finance/Sales Ops).
2. Guard-Trigger `DiscountApprovalEntryGuard` (before update, before delete): `addError` für **jeden** user-Kontext — auch Admins. System-Inserts (Apex) bleiben möglich; Test-Cleanup nur über @SeeAllData=false-Fixtures, nie über Delete produktiver Daten.

`CreatedDate` ist der Zeitstempel der Entscheidung (system-gesetzt, nicht änderbar — dasselbe Argument wie bei CreatedDate-Backdate-Messung SCRUM-390).

## Datenmodell

### Neu: Konfiguration (Sales Ops pflegt, AC4)

`Discount_Approval_Config__c` — Singleton (AutoNumber `CFG-{0000}`, genau ein Datensatz, Validierung/Trigger erzwingt Maximalität):

| Feld | Typ | Semantik |
|---|---|---|
| `Level2_Approver__c` | Lookup→User | „Head of Sales"-Entscheider. **Kein Rollen-Name hartkodiert** — Org hat keine solche Rolle (gemessen); Sales Ops setzt den User. Fallback-Regel siehe Eskalation. |
| `Reminder_Working_Days__c` | Number (Default 2) | AC9: Mahnung nach X Werktagen ohne Entscheidung |
| `Escalation_Grace_Working_Days__c` | Number (Default 2) | Eskalation X Werktage nach Mahnung (Offener Punkt O-2) |
| `Reapproval_Amount_Change_Pct__c` | Percent (Default 10) | AC8: Betragsänderung „signifikant" ab dieser relativen Schwelle |

`Discount_Policy_Band__c` — Kind (Lookup→Config, Master-Detail würde Löschen der Konfiguration erben → Lookup):

| Feld | Typ | Semantik |
|---|---|---|
| `Band_Min_Amount__c` / `Band_Max_Amount__c` | Currency | Deal-Band; Max leer = unbegrenzt. **Genau ein Band mit leerem Max muss existieren** (Base-Band, Trigger-Validierung) |
| `No_Approval_Upto_Pct__c` | Percent | Rabatt ≤ → keine Freigabe (AC1) |
| `Manager_Upto_Pct__c` | Percent | Rabatt ≤ → nur Manager (AC2) |
| `Requires_HeadOfSales_Above__c` | Checkbox | Rabatt > Manager_Upto → Manager **und dann** Head of Sales (AC3). false und über Manager_Upto → Ablehnung ohne Chance auf Won (harte Policy-Sperre, Botschaft nennt den Band) |

Bandevaluation: `Band_Min_Amount__c <= Opportunity.Amount <= Band_Max_Amount__c`; `Amount = null` → Base-Band (Min 0, Max leer). Kein Band gefunden → konservativ: Manager-Freigabe erforderlich (Offener Punkt O-4).

### Neu: Antrag `Discount_Request__c` (Lookup→Opportunity, **nicht** Master-Detail)

Lookup statt Master-Detail, damit Historie/Antrag auch bei Löschen der Chance erhalten bleibt (AC11) und Sharing nicht an den Parent gekoppelt ist.

| Feld | Typ | Semantik |
|---|---|---|
| `Opportunity__c` | Lookup→Opportunity (required) | bezogene Chance |
| `Requested_Discount_Pct__c` | Percent(5,2) | Snapshot des Rabatts bei Antragstellung |
| `Reason__c` | TextArea(1000) | Grund des Reps (kopiert aus `Discount_Reason__c`, s.u.) |
| `Status__c` | Picklist: `Pending`/`Approved`/`Rejected`/`Invalidated` | system-gesteuert + Entscheidung via Controller |
| `Current_Level__c` | Picklist: `Manager`/`Head_Of_Sales` | Stufe, die gerade entscheidet |
| `Current_Approver__c` | Lookup→User | effektiver Approver **nach Delegations-Auflösung**; system-gesetzt |
| `Requested_By__c` | Lookup→User | = OwnerId bei Anlage; Selbstfreigabe-Guard (AC5) |
| `Opportunity_Amount_Snapshot__c` | Currency | Snapshot für AC8 |
| `Line_Item_Count_Snapshot__c` | Number | Snapshot für AC8 (Produkte hinzugefügt = Count gestiegen) |
| `Decision_Comment__c` | TextArea(1000) | Kommentar bei Approved/Rejected (AC7) |
| `Decision_By__c` / `Decision_Date__c` | Lookup→User / DateTime | system-gesetzt bei Entscheidung |
| `Reminded__c` / `Reminded_On__c` | Checkbox / DateTime | Eskalations-State (AC9) |

Status-Übergänge: `Pending(Manager)` --Approve, 2-stufig--> `Pending(Head_Of_Sales)` --Approve--> `Approved`; --Reject--> `Rejected`; nachträgliche Änderung der Chance --> `Invalidated` (AC8). `Approved` schreibt zurück auf die Opportunity (445-Felder): `Discount_Approval__c='Approved'`, `Approved_Discount_Value__c=Requested_Discount_Pct__c`, Decision-Felder — der bestehende Handler-Writeback-Muster bleibt erhalten, wird aber aus dem Service aufgerufen.

### Neu: Vertretung `Discount_Delegation__c` (AC6)

`Delegator__c` (Lookup→User), `Stand_In__c` (Lookup→User), `Start_Date__c`, `End_Date__c` (Date). **Automatisches Ende = Fenster ist abgelaufen** — Auflösung fragt `Start_Date__c <= TODAY <= End_Date__c` ab, kein Job nötig. Guard-Trigger: `Stand_In__c != Delegator__c` (sonst addError — AC5), `End_Date__c >= Start_Date__c`, nur Delegator selbst oder Sales Ops (modifyAll via PS) darf editieren/löschen. Ketten-Delegation (Stand-in delegiert weiter) ist Out of Scope (O-6).

### Neu: Historie `Discount_Approval_Entry__c` (AC11)

`Request__c` (Lookup→Discount_Request__c), `Action__c` (Picklist: `Submitted`/`Approved`/`Rejected`/`Reminded`/`Escalated`/`Invalidated`), `Actor__c` (Lookup→User), `Level__c` (Picklist Manager/Head_Of_Sales, optional), `Comment__c` (TextArea), `Discount_Pct_Snapshot__c` (Percent), `Opportunity_Amount_Snapshot__c` (Currency). Kein Edit/Delete-Feld, kein User-Edit (ADR-4). Zeitstempel = CreatedDate.

### Opportunity: ein neues Feld + ein geändertes ValRule-Verhalten

- **Neu:** `Discount_Reason__c` (TextArea 1000, Rep pflegt) — AC7 verlangt „the reason the rep gave"; Auto-Anlage des Antrags kopiert ihn. FLS: editable in `SCRUM509_DiscountApproval_Rep`, read-only für alle anderen PS (expliziter Eintrag pro PS, house rule).
- `No_Won_Without_Approval` (ValRule): **deaktivieren** (`active=false`, Datei bleibt im Repo mit Vermerk) — eine ValRule-Formel kann keine Konfigurationsobjekte lesen; der Gate wechselt in Apex (unten). `Discount_Hard_Cap_25` bleibt unverändert aktiv (statischer Sicherheits-Cap, unabhängig von Konfiguration).

## Close-Won-Gate und Invalidierung (Apex, in `DiscountApprovalTrigger`/erweiterter `DiscountApprovalHandler`)

**before update, Stufe → Closed Won:** Konfiguration laden (1 SOQL/Trigger-Kontext, static cache), Band evaluieren:

1. Rabatt ≤ No_Approval_Upto → durchlassen (AC1).
2. Sonst: aktueller (neuester, nicht Invalidated) Antrag der Chance muss `Status='Approved'` sein **und** decken: `Approved_Discount_Value__c >= Discount_in_Pct__c`, Betragsänderung ≤ `Reapproval_Amount_Change_Pct__c`, LIC-Count ≤ Snapshot. Otherwise `addError` mit klarer Meldung (stufengerecht: „Manager-Freigabe ausstehend" / „Head-of-Sales-Freigabe ausstehend" / „Freigabe invalidiert — neuer Antrag erforderlich").
3. Fehlt der Antrag ganz (Bestands-Chancen, AC12): Der Won-Versuch wird abgelehnt; **der Antrag entsteht beim nächsten Save** (Zweipass). *Korrektur 2026-12-06 nach PR-Review #239 — plattformgemessen (Developer-Notizen Runde 4): Trigger-DML in einer per addError abgelehnten Single-Record-DML-Operation wird zurückgerollt (`allRequests=0` nach Ablehnung). Die Ursprungsfassung („Auto-Anlage im gleichen Trigger-Durchlauf … und dann addError") setzte Persistenz voraus und ist plattformseitig falsch.* Echter Ablauf: Won-Versuch 1 → Ablehnung mit „…could not be attached in this save — save again"; erneuter Save (ohne Stufenwechsel) → Antrag entsteht und persistiert; Won-Versuch 2 → Ablehnung als „pending". So greift der Prozess für existierende Chancen ohne Migration — mit einem zusätzlichen Speichervorgang.

**Invalidierung (AC8), before update:** existiert `Status='Approved'`-Antrag und (`Discount_in_Pct__c` > `Approved_Discount_Value__c` ODER relative Amount-Änderung > Konfig-Schwelle ODER Anzahl OpportunityLineItem gestiegen über Snapshot) → Antrag `Invalidated` + Historie-Eintrag + Opportunity-State zurück auf `Pending`-Pfad (Auto-Anlage nach Regel 3). LIC-Count: **eine** Aggregate-SOQL (`SELECT OpportunityId, COUNT() FROM OpportunityLineItem WHERE OpportunityId IN :triggerNew GROUP BY OpportunityId`) — keine SOQL in Schleife.

**Antrags-Anlage (ersetzt 445-Handler-Schritt 2):** Rabatt > No_Approval_Upto des Bands, kein Pending-/gültiger Approved-Antrag → `Discount_Request__c` anlegen (Snapshot-Felder, Reason, OwnerId = ausführender User = Rep), `Discount_Approval__c='Pending'`, `Approval_Requested_On__c=NOW()`, Approver-Auflösung (CMOM `DiscountApprovalManager__c` wie 445 + Delegation + Level2), FeedItem-Benachrichtigung an den effektiven Approver (Queueable, house pattern `DiscountApprovalNotification`). Bulk: 1 CMOM-SOQL + 1 Delegation-SOQL + 1 Config-SOQL + 1 LIC-Aggregate pro Trigger-Kontext, Maps statt Loops, 1 enqueueJob pro Batch (house 445-@testVisible-Zählermuster für Tests).

**Selbstfreigabe-Guard (AC5):** Controller und Service verwerfen jede Entscheidung, bei der `Current_Approver__c == Requested_By__c`; Delegation mit `Stand_In__c == Delegator__c` wird anlage-/änderungsimmediate abgelehnt; zusätzlich: Antrag muss `Status='Pending'` und `Current_Approver__c == UserInfo.getUserId()` sein, sonst addError/Exception. Negative FLS+runAs-Test verpflichtend (house: PS gewährt, Profile verwehren — Negativtest gegen **fehlende** PSs, house rule SCRUM-421/430/440).

## Eskalation (AC9)

`DiscountApprovalEscalationScheduler` (Cron, nightly, house pattern `OpportunityOverdueScheduler`) + `DiscountApprovalEscalationBatch` (chunk 200):

- **Mahnung:** Pending, `Approval_Requested_On__c` + Reminder_Working_Days Werktage vergangen, `Reminded__c=false` → FeedItem an aktuellen Approver (Queueable), `Reminded__c=true`, `Reminded_On__c=NOW()`, Historie `Reminded`.
- **Eskalation:** gemahnt + Escalation_Grace_Working_Days vergangen, weiterhin Pending → bei `Current_Level__c='Manager'` und Band `Requires_HeadOfSales_Above__c=true`: `Current_Level__c='Head_Of_Sales'`, `Current_Approver__c`=Level2_Approver (Delegation aufgelöst), Historie `Escalated`, Benachrichtigung. Bei bereits `Head_Of_Sales` oder fehlendem Level2_Approver: Status bleibt Pending, Historie `Escalated`, Benachrichtigung an Requester **und** Sales-Ops-Gruppe (Fallback O-5).
- Werktage = Mo–Fr (keine Feiertagstabelle; O-3). Deadline-Arithmetik in Apex, Test org-agnostisch (house rule SCRUM-424: keine BusinessHours-TZ-Assertions — Prod läuft auf America/Los_Angeles).
- Messpunkt aus SCRUM-445/505: `CronTrigger`/`ScheduledJob` in Test-Org **nicht** querybar — Evidenz = `System.schedule` akzeptiert + AsyncApexJob nach erstem Fire.

## Entscheidungs-UI (AC7)

LWC `discountApprovalPanel` (house pattern `betreuunguebergabe`/`CustomerTransferController`): auf der Antrags-Record-Seite, zeigt Chance, angeforderter Rabatt, Grund, Ohne-Rabatt-Ansicht (`Amount / (1 - Discount_in_Pct__c/100)` als Formel- oder Controller-Feld), Historie der Related List; Buttons Approve/Reject + Kommentar → `DiscountApprovalController` (@AuraEnabled) → Service (Guards oben) → Historie + Writeback + Benachrichtigung. **Kein** Freigeben per Picklist-Edit auf der Opportunity mehr (445-Weg wird durch den Antrag ersetzt; `Discount_Approval__c` bleibt System-State, SCRUM445_Discount_Manager-PS verliert ihre Edit-Bedeutung — wird durch `SCRUM509_DiscountApproval_Approver` + Controller ersetzt, 445-PS bleibt für Read bestehen).

List Views (Source, house shape — Spalten-Tokens für Custom Objects **nicht aus dem Kopf**, vor Commit an einem retrieve/Deploy verifizieren, house rule „never guess a platform name"): `My_Discount_Requests` (OwnerId = current user), `Pending_My_Approval` (Current_Approver__c = current user, Status Pending). Opportunity-seitig: Related List der Anträge (Classic-Layout im Repo; Lightning-Platzierung = Org-Schritt, s.u.).

## Sharing (Messung 2026-12-06: **0 Public Groups** in Test-Org → Sharing Rules würden manuelle Gruppenpflege brauchen; Stats-Objekte sind auch nicht über `sf project retrieve` verfügbar)

Entscheidung: OWD `Private` für `Discount_Request__c`, `Discount_Approval_Entry__c`, `Discount_Delegation__c`; Zugriff über

1. **Owner**: Antrag-Owner = Requester (bei Auto-Anlage = ausführender Rep).
2. **Apex-managed Sharing**: Service inserted `Discount_RequestShare`/`Discount_Approval_Entry__Share` (Read) für aktuellen Approver + Stand-In und für Requester/Approver bei Historie-Einträgen. **Verpflichtender Probe-Punkt (house 505):** DML läuft gemessen im FLS-Modus des agierenden Users — Share-Insert in **allen drei Write-Pfaden** proben (Rep-Anlage, Approver-Entscheidung, Escalation-Batch). Wenn ein Pfad plattformsseitig blockt: Fallback = Public Group + Sharing Rule als Org-Schritt (dann hier nachziehen, nicht still lassen).
3. **PS viewAllRecords**: `SCRUM509_DiscountApproval_Finance` und `_SalesOps` mit `viewAllRecords=true` auf Request+Historie (Org-weiter Read ohne Sharing-Schreibdruck), `_SalesOps` zusätzlich auf Konfiguration.
4. Konfiguration (`Config`/`Band`): OWD `Public Read Only` (Transparenz AC4/AC10 für alle), Edit nur via PS (`_SalesOps`: allowEdit + viewAllRecords) — Read-only für Reps ist damit erfüllt.
5. Delegation: OWD `Public Read Only` (Name+Zeitfenster unkritisch), Pflege via Trigger-Guard (nur Delegator/Sales Ops).

„Not to anyone else" für Anträge ist damit über Private OWD + Shares + viewAll-PS abgebildet; Negativtest (fremder Rep ohne PS sieht fremden Antrag nicht) verpflichtend.

## Permission Set Design (house pattern SCRUM445_*, nie Profile, jedes Feld explizit)

| PS | Objekt/FLS | Zweck |
|---|---|---|
| `SCRUM509_DiscountApproval_Rep` | Request: Read alle Felder (Create via System; FLS-create trotzdem setzen), `Discount_Reason__c` auf Opportunity **editable**, Config/Band Read (viewAllRecords) | Reps |
| `SCRUM509_DiscountApproval_Approver` | Request: Read + `Status__c`/`Decision_Comment__c` editable, Delegation CRUD (Guard: nur eigene), Config Read | Manager, Head of Sales, Stand-ins |
| `SCRUM509_DiscountApproval_SalesOps` | Config+Band: allowEdit+viewAllRecords; Request/Historie/Delegation: Read viewAllRecords; Mapping-Pflege via bestehendes `SCRUM445_DirectManager_Map` (unverändert) | Sales Ops |
| `SCRUM509_DiscountApproval_Finance` | Request+Historie: Read viewAllRecords, **kein** Edit/Delete irgendwo | Finance |
| `SCRUM509_DiscountApproval_Write` | Editable=true auf exakt die vom Mechanismus geschriebenen Felder (Request-Status/-Level/-Approver/-Reminded/Decision, Entry-Felder, Opportunity-445-State-Felder) + objectPermissions `viewAllRecords`+`modifyAllRecords` auf Request/Entry (Eskalations-Kontext kann sharen+editieren) | Automation: Scheduler-/Queueable-Kontext, CLI-Target-User, menschlicher Test-Account — **Zuweisung mit Read-back gehört in den Developer-Handoff** (house rule: Deploy ≠ Assign, sechs Mal verpasst) |

Bestehende `SCRUM445_Discount_Read/_Owner` bleiben (Read bzw. `Discount_in_Pct__c`-Edit); `SCRUM445_Discount_Manager` verliert Edit-Berechtigung über `Discount_Approval__c` im neuen Prozess → **anpassung: Edit-Flag auf false** (der Antrag ersetzt den Picklist-Edit), Read bleibt. `SCRUM445_Discount_System`/`_Notice`/`_DirectManager_Read` unverändert.

## Governor Limits / Bulk (AC12)

- Trigger: eine Config- + eine CMOM- + eine Delegation-SOQL + ein LIC-Aggregate **pro Trigger-Kontext** (static caches), keine SOQL in Schleifen, Maps für alle Lookups, 1 enqueueJob pro Batch.
- Eskalations-Batch: Chunk 200, eine SOQL pro Chunk, Historie/Share-Inserts gesammelt.
- Quartalsende-Test: 200+ Chancen/Anträge in **einer** DML-Transaktion mit @testVisible-Zählern (house 445-Muster: `mappingSoqlCount`/`enqueueCount`), Mixed-DML-Regel (SCRUM-442): PSA-/User-Fixtures in separater Transaktion.
- Historie-Inserts: 1 pro Aktion, gesammelt; Share-Inserts als Maps.

## Test-Pflichten (PR-Gate, house shapes)

- `SCRUM509DiscountApprovalTest`: Routing nach Band (AC1–3), Config-Änderung ohne Deploy wirkt (AC4), Selbstfreigabe-Guard positiv+negativ (AC5), Delegationsfenster aktiv/abgelaufen (AC6), Invalidierung durch Rabatt-Erhöhung/Änderung/Produkt-Zusatz (AC8), Eskalations-Batch Mahnung→Eskalation (AC9), Close-Won-Gate für Bestands-Chance (AC12), Bulk-Zähler.
- `SCRUM509DiscountFlsTest`: Rep ohne Approver-PS kann nicht entscheiden (runAs, Negative-Probe falsifizierbar: `System.assert(false)` im try **und** `isAccessible()/isUpdateable()=false`-Asserts — house 430/470-Lehre), Finance kann Historie nicht editieren, fremder Rep sieht fremden Antrag nicht.
- E2E Playwright: Antrags-Ansicht + Approve/Reject + blockiertes Closed Won (frontdoor.jsp globalSetup, kein `networkidle`, Locator pro Element proben).
- Gate-Skripte: `scripts/apex-gate.sh --base origin/master --tests SCRUM509*`, `scripts/fls-check.sh` für jedes neue Feld.

## Org-Setup-Schritte (Read-back in Developer-Handoff + DevOps-Release-Kommentar)

1. Konfig-Singleton + Base-Band + mindestens ein Sales-Ops-Band anlegen (Daten, kein Deploy) — Read-back per SOQL.
2. `SCRUM509_*` PSs zuweisen: CLI-Target-User, menschlicher Test-Account, Test-Fixtures — Read-back `PermissionSetAssignment` + ein Feld über echte Session lesen (house rule).
3. LWC auf Request-Record-Seite (App Builder) + Related List auf Opportunity Lightning Page platzieren; Classic-Layout kommt aus dem Repo.
4. Probe: Apex-managed Sharing in allen drei Write-Pfaden (siehe Sharing-Abschnitt) — Befund in die Dev-Notizen.
5. Prod-Release: gleiche Schritte in Prod-Org (DevOps), Config-Werte sind Org-Daten → in Prod von Sales Ops pflegen lassen, nicht aus Test-Org kopieren.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] O-1: Wer ist „Head of Sales" konkret? Org hat keine solche Rolle (gemessen 2026-12-06; Kandidaten: SVP Sales & Marketing, VP North American Sales). Design hält es als Config-Wert (`Level2_Approver__c`) → keine Rework-Kosten. Entscheidung: @user/@po-agent.
- [ ] O-2: Eskalations-Frist nach Mahnung — Default 2 Werktage, konfigurierbar. Bestätigung: @po-agent.
- [ ] O-3: Feiertagskalender — Out of Scope (Mo–Fr). Wenn gewünscht, eigener Ticket-Kandidat.
- [ ] O-4: Verhalten ohne passendes Band — konservativ „Manager-Freigabe erforderlich". Bestätigung: @po-agent.
- [ ] O-5: Fallback-Eskalation ohne höhere Stufe — Benachrichtigung an Requester + Sales Ops. Bestätigung: @po-agent.
- [ ] O-6: Ketten-Delegation — Out of Scope.
- [ ] O-7: `Discount_Hard_Cap_25` bleibt statisch 25 %; Konfigurierbarkeit später auf Wunsch (PO-Kandidat).

## Review-Nachtrag PR #239 (2026-12-06, Architect-Agent — REQUEST_CHANGES)

Messprotokoll: `sf apex run` gegen Test-Org 2026-12-06 22:36–22:41 (CLI-User devops-agent@cline.test), Code-Stand `origin/feature/SCRUM-509-discount-approval` @ 394eb60, CI-Run 47701279201 (Head 394eb60, alle 5 Checks grün). Die sechs Befunde RB-1..RB-6 sind Pflicht-Fixes vor der Tester-Übergabe.

### RB-1 (Pflicht): `Trigger.new` ist im before-delete-Kontext NULL — alle drei Guard-Trigger craschen bei jedem Delete

Messung: Throwaway-`Discount_Delegation__c` (Delegator = CLI-User, SalesOps-PS inhabe, alle Feldwerte gültig, Stand-in ≠ Delegator) → `delete` scheitert an `DiscountDelegationGuard` mit `CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY ... execution of BeforeDelete ... line 19 ...: []` — Zeile 19 ist exakt die `for (d : Trigger.new)`-Schleife; keine addError-Bedingung des Guards kann auf diesen Datensatz passen (cause=null, leerer Fehlertext = Crash, keine Guard-Meldung). Dasselbe Muster erklärt den in Runde 3 gemessenen, damals unerklärten BandGuard-NPE („Zeile 12" = `for (b : Trigger.new)`). Die Dev-Notiz „Trigger.new ist in BeforeDelete nie null" ist damit widerlegt.

Konsequenzen im Ist-Stand: (1) Delegationen sind nicht löschbar (AC6-Betrieb: eine falsche Delegation lässt sich nur zurückdatieren, nicht entfernen); (2) Entry-Delete wird zufällig erzwungen (AC11-Löschung funktioniert faktisch), aber mit kaputtem Fehler statt Guard-Text — der ac11-Delete-Assert (`contains('EntryGuard')`) besteht auch auf einen Crash; (3) die Band-Guard-Invariante wird beim Delete nie erzwungen (die addError-Schleife läuft über `Trigger.new`; `leavingNullMax.putAll(incomingNullMax)` ist im Delete-Zweig Totcode).

Fix: Delete-Zweige aller drei Guard-Trigger über `Trigger.old`/`Trigger.oldMap` laufen lassen, addError auf den Old-Datensatz. Tests: (a) ac11-Delete-Assert prüft den Guard-TEXT ('append-only') wie der Update-Zweig — ein Crash darf nicht mehr durchgehen; (b) Delegation-Delete-Test: Delegator und Sales Ops dürfen löschen, Fremder nicht; (c) Band-Delete: Löschung des letzten Base-Bands wird abgelehnt, Löschung eines nicht-letzten geht.

### RB-2 (Pflicht): 2-stufige Freigabe verliert Stufen-1-Historie und Kommentar (AC11/AC3/AC7)

`DiscountApprovalService.decide()` Eskalations-Zweig (Manager approvt, Band `Requires_HeadOfSales_Above=true`): hebt Stufe und Approver hoch und benachrichtigt — schreibt aber KEINEN `Discount_Approval_Entry__c` und verwirft den Kommentar des Managers. AC11 verlangt die vollständige Historie („who approved which discount, when and with which comment"); der ac3-Test kodiert die Lücke als Erwartung (`assertEquals(2, entries.size(), 'AC11: Submitted + Approved.')`).

Fix: Im Eskalations-Zweig Eintrag `Action__c='Approved'`, `Level__c='Manager'`, `Comment__c=<Kommentar>` schreiben, bevor der Antrag auf Stufe 2 gehoben wird. ac3 erwartet danach 3 Einträge (Submitted + Approved@Manager + Approved@Head_Of_Sales) und prüft den Manager-Kommentar in der Historie.

### RB-3 (Pflicht): Sharing weicht von Design und PO ab — viewAll statt Shares

Gemessen: `SCRUM509_DiscountApproval_Approver` hat `viewAllRecords=true` auf `Discount_Request__c` UND `Discount_Approval_Entry__c`; es gibt KEINEN Share-Insert in irgendeinem Schreibpfad (`buildShare`/`buildEntryShare` im Service haben null Aufrufer — toter Code). Der FlsTest-Assert meldet „the approver sees the request via the managed share" — falsch: der Approver sieht via viewAll. PO-Anforderung (Ticket-Kommentar 24369): sichtbar für Requester, aktuellen Approver inkl. Stand-in, Sales Ops und Finance — „and not to anyone else". Mit viewAll auf der Approver-PS sieht JEDER PS-Inhalter (alle Manager) ALLE Anträge.

Fix (Design-konform; §Sharing bleibt gültig): Shares in allen drei Schreibpfaden inserten — Handler `runRequestPass` (Request-Read-Share für aktuellen Approver + Stand-in + Requester; Entry-Shares analog), `decide()` (Share für den nächsten Approver beim Stufenwechsel, Entry-Share für Requester bei Entscheidung), Escalation-Batch (Share für den eskalierten Approver). viewAll auf Request/Entry aus der Approver-PS entfernen (Config/Band-viewAll bleibt — `getConfig()` wird per SOQL mit FLS-Enforcement gelesen). Share-Insert in allen drei Pfaden proben (house-505: DML läuft im FLS-Modus des agierenden Users; Befund in die Dev-Notizen). Falsifizierbarer Negativtest verpflichtend: ein ZWEITER Approver-PS-Inhaber ohne Beteiligung sieht den Antrag nicht (runAs-SOQL mit Sharing-Enforcement — die FlsTest-Klasse ist nicht `without sharing`; das Test-Muster existiert bereits). Falls die Plattform Share-Inserts in einem Pfad blockt: Fallback Public-Group + Sharing Rule als Org-Schritt — dann hier nachziehen, nicht still lassen.

### RB-4 (Pflicht): Write-PS verletzt ADR-4 und PO-CRUD

`SCRUM509_DiscountApproval_Write` hat aktuell auf `Discount_Approval_Entry__c`: edit=true, delete=true, modifyAllRecords=true; auf `Discount_Request__c`: delete=true, modifyAllRecords=true. ADR-4 Säule 1: „kein Permission Set erhält Edit/Delete auf dem Objekt" (append-only = doppelte Erzwingung FLS + Guard); PO-CRUD: Request „Delete = nobody". Die Mechanismus-Pfade (Trigger/Service/Batch/Controller) schreiben gemessen im System-Mode (house-445; Dev-Notizen Runde 1) → brauchen keine userseitigen Edit/Delete-Rechte.

Fix: Write-PS Entry → nur read; Request → delete=false. viewAll/modifyAll nur behalten, wenn ein realer Pfad sie braucht — dann im Kommentar begründen.

### RB-5 (Pflicht): Approver-PS braucht READ auf die Opportunity-445-Felder aus `decide()`/`load()`

SOQL erzwingt FLS auch in `without sharing`-Klassen (belegt durch den ac7-Bug „No such column Discount_Reason__c", Runde 6b). `decide()` selektiert `Discount_Approval__c`, `Approved_Discount_Value__c`, `Approval_Decided_By__c`, `Approval_Decided_On__c`, `Rejection_Reason__c`; `load()` zusätzlich `Discount_in_Pct__c`. Die Approver-PS hat keine Opportunity-Field-Permissions → ein Production-Approver mit nur Approver-PS bekommt „No such column". Die Dev-Ableitung „Production-Approvers brauchen Write-PS-Zuweisung" (Notizen Runde 2) ist damit unrichtig begründet und würde RB-3/RB-4 verschärfen: Write-PS auf einem Approver bedeutet Prozess-Bypass (ac12b: direkter Picklist-Edit auf `Discount_Approval__c` umgeht den Antrag) plus Voll-Sicht.

Fix: Approver-PS bekommt readable=true (editable=false) auf genau diese sechs Opportunity-Felder. Danach genügt Approver-PS allein für decide()/load() — verifizieren per Test: runAs mit NUR Approver-PS, load() und decide() laufen ohne Fehler.

### RB-6 (Pflicht): Org-Setup Schritt 1 offen — Feature in Test-Org vollständig inaktiv

Gemessen 2026-12-06 22:36: `Discount_Approval_Config__c` = 0 Sätze, `Discount_Policy_Band__c` = 0 Sätze → fail-open (`getConfig()=null` → Trigger no-op, kein Close-Won-Gate, keine Auto-Anlage, keine Routing-Logik). Der Tester kann kein E2E, solange kein Konfig-Datensatz existiert. Offen: Config-Singleton + Base-Band + mindestens ein echtes Band + `Level2_Approver__c` (Org-Setup-Schritt 1, Read-back per SOQL), `System.schedule` für den Eskalations-Batch (Evidenz: Accepted + AsyncApexJob nach erstem Fire; CronTrigger nicht querybar), LWC-Platzierung auf der Antrags-Record-Seite (Schritt 3). Erledigt und verifiziert (Architect-Probe): PS-Zuweisungen 5/5 für devops-agent@cline.test und Meerwais Osmani.

Restdaten im Test-Org nach Review: 1 Request + 1 Entry (Developer-Probe) und Delegation `a0PWU000007FPLR2A4` (Architect-Probe RB-1; Fenster auf 2026-12-04..2026-12-05 neutralisiert, ACTIVE_DELEGATIONS_TODAY=0; löschen erst nach RB-1-Fix möglich). Vor der Tester-Übergabe aufräumen oder als benannte Fixtures stehen lassen.

### Nicht blockierend (Hinweise für die Runden)

- ac11 nutzt `Action__c='Created'` — kein Picklist-Wert des Feldes (Submitted/Approved/Rejected/Reminded/Escalated/Invalidated; Apex-Inserts umgehen die Picklist-Validierung). Gültigen Wert verwenden, damit die Fixture realistisch ist.
- Rep-PS hat Delegation create/edit/viewAll=true — das Design gab Delegation-CRUD nur der Approver-PS („nur eigene"). Begründen oder reduzieren (Reps sind nie Basis-Approver; eine eigene Delegation würde bei ihnen nichts auflösen).
- `decide()` L316: wenn `getConfig()` null und `Current_Level__c='Head_Of_Sales'`, läuft `c.Level2_Approver__c` auf null-`c` → NPE statt sauberer Exception. Expliziten Guard ('Config fehlt') ergänzen.
- Opportunity-Classic-Layout führt keine Request-Related-List (Design L123). Das PO-Surfacing („Opportunity must surface pending or rejected requests") läuft über das 445-State-Feld `Discount_Approval__c`, das im Layout ist (verifiziert in origin/master) — die Related List bleibt Komfort/Lightning-Org-Schritt.
- Playwright-E2E ist Tester-Artefakt (Role Boundary) — korrekt nicht im PR; im Testen-Schritt zu liefern.

## Review Runde 2 — APPROVED (2026-12-07, Architect-Agent, Head eb90d65)

RB-1 bis RB-6 behoben und gegen Code/Org verifiziert (nicht gegen den Uebergabe-Bericht):

- **RB-1 ✓** Alle drei Guard-Trigger pruefen Deletes gegen `Trigger.old` (EntryGuard L12, DelegationGuard L25, BandGuard kontextsensitiv L14/L59 — beide unbedingten `Trigger.new`-Schleifen umgestellt); ac11-Delete-Assert prüft jetzt den Guard-**Text** (`contains('append-only')`), dazu die Negativtests `rb1_delegationDelete_…` / `rb1_bandDelete_…`.
- **RB-2 ✓** `decide()` schreibt `Approved@Manager` **mit Kommentar** vor dem HoS-Anstieg (Service L341-342, SYSTEM_MODE); ac3 assertiert 3 Entries inkl. `Level=Manager`, `Comment='Manager agrees'`.
- **RB-3 ✓** Share-Inserts in Service (L346/381/406), Handler (L198/215), Batch (L76); Approver-PS Request/Entry `viewAll=false`; Negativtest `rb3_secondApproverHolderWithoutInvolvementSeesNothing` gegen ao1 (nur Approver-PS); Org-Readback: 7 Request-Shares (Owner je Request + Manual Read auf Meerwais für DRQ-0001..0003).
- **RB-4 ✓** Write-PS Entry read-only (allowCreate/Edit/Delete=false), Request `delete=false`; `modifyAllRecords=false` ist Plattform-Zwang (Deploy-Verweigerung: Modify All hängt an Delete).
- **RB-5 ✓** Approver-PS liest die sechs Opportunity-Felder (Feldliste verifiziert); `rb5_approverOnlyPs_loadAndDecideRunClean` beweist: Approver-PS allein genügt für `decide()`/`load()`.
- **RB-6 ✓ (Org)** Readback per `sf apex run` (2026-12-07): Config 1× (reminder=2, grace=2, reapp=10, Level2=005WU000017tBhRYAU), Base-Band 1× (noAppr=5, mgrUpto=15, hoS=true, Amount 0..null), PSA 5/5 (devops-agent und Meerwais je alle 5 PS), Requests DRQ-0000..0002+ Pending/Manager.
- **Nice-to-haves ✓** `decide()` hat jetzt den expliziten `getConfig()==null`-Guard (Service L313-317); LWC im Manifest (LightningComponentBundle-Block).
- **CI**: Run 47719075624 auf Head eb90d65 — 5/5 grün (GitHub-API, verifiziert vom Architect).

### Entscheidungen zu den vier Review-Fragen (Developer, Kommentar 24374)

1. **ac9/Batch-Kontext — ANGENOMMEN.** Der Nacht-Batch ist Infrastruktur und braucht als Scheduler-User Org-weite Sicht (OWD Private, `viewAll` von Approver-PS runter) — „Scheduler-User = Admin" ist die konsistente Premisse, der Test spiegelt sie. Failure-Mode ist sichtbar (Job Failed) und transaktionssicher (unbehandelte Exception → Rollback, kein Teilstaat). **Release-Auflage für DevOps:** Schedule in Prod als Admin-User setzen; nach dem ersten Fire (03:00) AsyncApexJob Completed + Auswirkung (Reminded-/Escalated-Entries) belegen.
2. **FlexiPage-Zuweisung — SUPERSEDED von §Review-Runde-3 (Mechanismus-Entscheidung: actionOverrides, deploybar).** Meine Runde-2-Aussage „eine Plattform-Alternative existiert nicht" war falsch — der Tester hat den Widerspruch nachgewiesen (Kommentar 24408), und er ist am Repo verifiziert (SCRUM-508-Präzedenz, Details in §Review-Runde-3). Richtig bleibt nur: Die App-Zuweisung im App Builder selbst ist nicht SDR-deploybar — gebraucht wird sie aber nicht, die Aktivierung läuft über den CustomObject-Metadatentyp.
3. **AsyncApexJob-Evidenz nach erstem Fire** — nachholbar, gehört in den Testen-Nachweis (siehe 1.).
4. **LWC im Manifest** — erledigt.

### Neue Org-Fakten (gemessen Runde 7; im Skill `salesforce-platform-quirks` vermerkt)

Required-Felder sind ohne PS-Grant lesbar und in PS-FLS nicht deploybar („You cannot deploy to a required field"); `modifyAllRecords` hängt an `delete`; `SYSTEM_MODE` wird in Anonymous verweigert, in Trigger-/Controller-Kontext ist es erlaubt; User-Alias max. 8 Zeichen; `Trigger.new` ist im before-delete-Kontext NULL.

### Nebenbei akzeptierte Schnittänderungen

- Rep-PS Delegation `viewAll=true` (wiederhergestellt): Routing löst Delegationen im Rep-Kontext auf (OWD Private) — gemessen bricht ac6 ohne.
- Approver-PS Delegation `edit/delete=true`: Widerruf der eigenen Delegation (AC6-nah); DelegationGuard erzwingt Delegator/SalesOps.
- **SCRUM-510** (org-only defekte Klassen `LeadOwnerTakeoverBatch`/`Scheduler` in Test-Org; ~190 „Dependent class is invalid" bei jeder Voll-Source-Validierung): **kein** 509-Blocker (Delta-CI grün) — braucht Org-Surgery; Zuweisung/Entscheidung beim User.

## Review Runde 3 — Mechanismus-Entscheidung zum E2E-Blocker (2026-12-07, Architect-Agent)

**Ausgangslage (Tester, Kommentar 24408):** AC7/AC10-E2E blockiert — die FlexiPage `Discount_Request_RecordPage` (0M0WU00000FMtzh0AD) ist deployed, aber nicht aktiv: Auf DRQ-0003 erscheint das Standard-Layout, alle 5 Panel-Marker false. Ursache: Es fehlte der `actionOverrides`-Eintrag in `objects/Discount_Request__c/Discount_Request__c.object-meta.xml`, der die Seite als Org-Default aktiviert. *(Korrektur Runde 4: Die Datei existierte bereits — 13 kuratierte Zeilen; mein „per ls-tree verifiziert"-Verweis auf ihre Nichtexistenz war falsch: falscher Pfad im `git show` und ein grep-Muster, das auf den Objektnamen `Discount_Request__c.object-meta.xml` nicht treffen kann. Vgl. Developer-Notizen Runde 8 und Kommentar 24410.)*

**Korrektur der Runde-2-Entscheidung:** Die Aussage „eine Plattform-Alternative existiert nicht" war falsch. Verifizierter Präzedenzfall im Repo: SCRUM-508 (Squash 53f8db9 auf master; Prod-Release 16ede85 „alle Read-backs bestätigt") aktiviert seine Record Page exakt so — `objects/Commission_Statement__c/Commission_Statement__c.object-meta.xml` mit actionOverrides-Eintrag (Deploy 0AfWU00000dic1V0AQ: 9/9, 0 Fehler; Org-Readback im retrieved XML). 508-Notizen (master, `docs/SCRUM-508-notizen-dev.md` L78-94): actionOverrides macht die Seite zum Org-Default, die Setup-UI-Zuweisung ist damit gegenstandslos. Mein Fehler: Die Haus-Präzedenz war nicht geprüft — obwohl die FlexiPage-Datei dieses Branch selbst „House-Pattern: Commission_Statement_RecordPage" zitiert.

**Entscheidung: Option (a) — actionOverrides. Option (b) (Setup-UI-Zuweisung) ist verworfen:** sie wäre genau der org-only-Schritt, der in Prod manuell wiederholt werden müsste — der Drift-Modus, an dem das Projekt dreimal gescheitert ist (AGENTS.md).

**Umsetzung (Developer-Agent, ~10 Zeilen XML):**
- Datei `force-app/main/default/objects/Discount_Request__c/Discount_Request__c.object-meta.xml` — war bereits vorhanden (kuratierte 13-Zeilen-Definition; das Delta war lauter actionOverrides, umgesetzt in 5c38ec9 + bd1ba49) — **vollständige** CustomObject-Definition (label/pluralLabel/nameField/sharingModel/deploymentStatus/description wie deployed; CustomObject-Metadaten sind pro Datei komplett, Divergenz zur Org würde das Objekt verändert) **plus** actionOverrides-Eintrag in der Form der 508-Präzedenz: `actionName=View`, `content=Discount_Request_RecordPage`, `formFactor=Large`, `skipRecordTypeSelect=false`, `type=Flexipage`.
- Referenz-Zustand per Retrieve holen — CLI-Quirk aus 508-Notizen L65-68: `sf project retrieve start --output-dir <Unterverzeichnis>` meldet „Nothing retrieved" und schreibt nichts; OHNE `--output-dir` (Projekt-Default force-app) funktioniert. Nur die object-meta.xml committen (508-House-Regel: enable*-Flags und Feld-Dateien bleiben raus, wenn sie deployed sind).
- Deploy nach Test-Org + Read-back: retrieved Objekt-XML enthält den actionOverrides-Eintrag; danach Panel-Marker auf einem Record (E2E = Tester, Probe-Spec liegt in Commit d164a4b).
- Prod beim Release: dieselbe Datei deployt mit — kein Handklick, überlebt den Org-Wechsel.

**CI-Status (API-verifiziert 2026-12-07):** Run 47762898250 auf b3eb692 und Run 47766121893 auf d164a4b (Tester-Artefakte) beide completed/success — der Drift-Gate-Hinweis des Testers (>2 h in_progress) hat sich erledigt, das Gate ist durchlaufen. Merge-Verdict bleibt der jeweils letzte Head.

**SCRUM-510** bleibt offene User-Entscheidung (Org-Surgery); Delta-Tests sind nicht betroffen.

## Review Runde 4 — Delta-Review actionOverrides: APPROVED (2026-12-07, Architect-Agent, Head bd1ba49)

Delta gegen 2c1b827 verifiziert (git diff, nicht Übergabe-Bericht): **eine** Produktivdatei, Nettodiff exakt **+7 Zeilen** — der actionOverrides-Block (`actionName=View`, `content=Discount_Request_RecordPage`, `formFactor=Large`, `skipRecordTypeSelect=false`, `type=Flexipage`) in der bewährten 508-Form; `content` matcht den FlexiPage-Dateinamen; die kuratierte 20-Zeilen-Datei enthält keine enable*-Flags und keine System-Overrides (bleiben org-seitig, 508-House-Regel). Developer-Belege: Validate 0AfWU00000djQ7x0AE (40/40), Test-Org-Deploy (40 passing), Org-Retrieve-Readback (View-Eintrag vorhanden, 3 View-Einträge inkl. System-Fallbacks) — die Aktivierung selbst beweist der E2E (Tester, Probe-Spec in d164a4b). Die Korrektur zu Runde 3 (Datei war vorhanden) stimmt: `git cat-file -e 2c1b827:<pfad>` bestätigt den Vorab-Zustand.

**CI:** Run 47776819936 auf bd1ba49 zum Reviewzeitpunkt in_progress; Merge-Auflage bleibt: grüner Run auf dem finalen Head (DevOps).

---

Autoritative Build-Spec: dieses Dokument (Commit auf `feature/SCRUM-509-discount-approval`). Der Jira-Kommentar ist die Kurzfassung — bei Namens-/XML-Details gilt **nur** die Repo-Datei (Jira-Markup korruptiert Doppel-Unterstriche und XML).
