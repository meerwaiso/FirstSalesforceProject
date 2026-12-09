# SCRUM-517 Paket 5 — Test-Org-Bereinigung: Inventory

**Stand:** 2026-12-09, Developer-Agent. **Status: VOLLSTÄNDIG 09.12. — Trigger, 6 Klassen, 2 PS
(Developer: Tooling DELETE / Apex DML) und die 3 Felder (User: UI) gelöscht; alle Löschungen
mit Read-back verifiziert, fls-check ×3 meldet Abwesenheit (§7).**
Prod-Existenzliste: **geliefert** (DevOps, Kommentar 24509, 09.12.) — Prod-Spalten damit gefüllt.
**In Prod wird nichts gelöscht** (Ticket-Regel). Repo-Seite (master) vollständig gemessen;
Org-Seite (Test-Org) am 2026-12-09.

Spalten gemäß ADR-5: Artifact / Test-Org / Prod / master / Entscheidung / Beleg.

---

## 1. Apex-Klassen (6) — GELÖSCHT 09.12. (Prod-Liste: 0 von 6 vorhanden)

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| SCRUM382CustomerSinceDaysVisibilityTest | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | Tooling-Query + DELETE `01pWU00000SOex3YAD`; §7 |
| SCRUM410TesterVerificationTest | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | DELETE `01pWU00000STFA1YAP`; §7 |
| SCRUM438SLAPauseTest | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | DELETE `01pWU00000Sp55ZYAR`; §7 |
| SCRUM438SLAScaleTest | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | DELETE `01pWU00000Snl5hYAB`; §7 |
| SCRUM434Probe | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | DELETE `01pWU00000Sivk1YAB`; §7 |
| DevOpsFieldCheck341 | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | DELETE `01pWU00000SCpHxYAL`; §7 |

**Master-Code-Nutzung:** grep über classes/triggers/permissionsets/flows der 6 Namen →
**null Funktionstreffer** (keine Referenz irgendwo). Verify nach Löschung:
ApexClass-Query über alle 6 Namen → **0 Zeilen**.
**Nicht verwechseln (DevOps 24509):** SCRUM382CustomerSinceDaysTest + …FlsTest sind andere
Klassen — unberührt.

## 2. Trigger CasePriorityTrigger — GELÖSCHT 09.12. (Prod: 0 Zeilen)

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| CasePriorityTrigger | existierte → gelöscht | nein (24509: 0 Zeilen) | fehlt | **GELÖSCHT 09.12.**, verify 0 Zeilen | Tooling DELETE `01qWU000009y7npYAA`; §7 |

Master-Tests referenzieren ihn nur **kommentierend** — und zwar seinen DEFECT:
SCRUM420EscalationKundeTest L328–345 und SCRUM437ProblemSerieTest L374–388 dokumentieren
„in der ORG installierter CasePriorityTrigger wirft bei JEDEM AccountId-CaseInsert unter
runAs `Variable does not exist: tmpVar1` (buildBatchData:112, Bind an VIP_Customer__c
scheitert an FLS)" und Umgehen: Cases OHNE AccountId. **Kein Test assertet Trigger-Wirkung**
(SCRUM365OpenCasesCountTest L140 asserted Count-Inertheit, nicht Priority).
**Nachweis nach Löschung (PO 24510 Schritt 4):** die 6 referenzierenden Master-Testklassen
(SCRUM365OpenCasesCountTest, SCRUM390OverdueCaseTest, SCRUM420EscalationKundeTest,
SCRUM437ProblemSerieTest, SalesDepartureHandoverTest, Scr483TesterRegressionTest)
**46/46 PASS** (Run 09.12., 103.8 s) — §7.

**Abhängigkeit (eingehalten):** Trigger liest `Account.VIP_Customer__c` → Reihenfolge
Trigger → PS SCRUM333_VIP_Customer → Feld (PO 24510.1) — so ausgeführt (§7).

## 3. Org-only Permission Sets (2) — GELÖSCHT 09.12. via Apex DML

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| SCRUM329_Testfeld2008 | existierte → gelöscht | nicht in der DevOps-Liste erhoben; PO-Anweisung 24510 deckt Löschung ab (Test-Org-only, master: fehlt) | fehlt | **GELÖSCHT 09.12.**, verify 0 PS + 0 PSA | Apex DML `0PSWU00000VSTW04AP`; §7 |
| SCRUM333_VIP_Customer | existierte → gelöscht | dito | fehlt | **GELÖSCHT 09.12.**, verify 0 PS + 0 PSA | Apex DML `0PSWU00000VaeDB4AZ`; §7 |

Haus-Regel: **kein CLI-remove** — PS-Löschung via Apex DML (`sf apex run`, Admin).
**Gemessen:** Reine PS-Löschung scheitert an `DEPENDENCY_EXISTS` („assigned to one or more
users") → **PSA-Zeilen zuerst löschen** (beide PS waren Assignee `005WU000017tEKLYA2` zugewiesen),
dann PS. Verify: PermissionSet-Query 0 Zeilen, PermissionSetAssignment-Query 0 Zeilen.

## 4. Felder

### 4a. Löschkandidaten (3) — GELÖSCHT 09.12. vom USER (UI), verifiziert

| Feld | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| Contact.Testfeld2008__c | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12. (User-UI)**, verify 0 Zeilen + fls-check | describe 2026-12-09; kein Code/Layout-Treffer; §7 |
| Opportunity.MeinNeuesFeld__c | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12. (User-UI)**, dito | nur Kommentar OpportunityRiskService L150; §7 |
| Account.VIP_Customer__c | existierte → gelöscht | nein (24509) | fehlt | **GELÖSCHT 09.12. (User-UI)**, dito | nur Kommentare (Scr483 L37, SalesDepartureHandover L343, SCRUM420 L26/336); §7 |

**Warum blockiert (beide Messungen, 09.12.):**
(a) Der Standard-Mechanismus (destructiveChanges-Manifest) liegt unter der User-Deny-Regel
`*destructiveChanges*` — Agent-Befehle damit sind gesperrt.
(b) Tooling-API-DELETE (`sf data delete record -s FieldDefinition -i <id> -t`) wurde von der
Test-Org mit `INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY` abgelehnt; die FieldDefinition-Id
ist in den Tooling-Antworten dieser Org maskiert (Id-Spalte = Platzhalter `000000000000000AAA`,
DurableId trägt nur einen Key-Token `00NWU…`).
→ **Löschstück:** `manifest/scr517-p5-drop-fields.xml` (committed, mit Ausführungsanweisungen —
UI bevorzugt). PO-Kommentar 24510 Schritt 5 / User-Weisung 08.12.
→ **User hat gelöscht (09.12., UI):** Verify FieldDefinition-Query ×3 = **0 Zeilen**;
`fls-check.sh` ×3 = „1. Existenz NEIN … URTEIL: Das Feld fehlt wirklich" (PO-Schritt 4 ✓, §7).

### 4b. NICHT löschbar — PO-Entscheidung 09.12. (Kommentar 24510.2): BLEIBEN

| Feld | Befund | Beleg |
|---|---|---|
| Account.Active__c | **4 master-Layouts referenzieren das Feld**; Prod: vorhanden (24509) | Account-Account Layout L192, Sales L70, Marketing L88, Support L52 |
| Account.Absence_* (8 Felder) | **master-Code nutzt 5 davon direkt**; Prod: alle 8 vorhanden (24509) | AbsenceSyncHandler.cls + AbsenceSyncTrigger.trigger + SCRUM457AbsenceSyncTest + SCRUM488AbsenceFixtureTest |

→ PO hat entschieden: bleiben (Kollisionsauflösung zugunsten der Ticket-Regel „nicht von
master-Code genutzt"). Die Source-Control-Lücke (Metadaten nur in der Org) geht als
**eigenes Folge-Ticket** (PO legt es an — Backlog ist PO-Domäne), nicht als Löschung.

### 4c. Nicht in Test-Org gefunden (2026-12-09 gemessen) — keine Löschaktion (PO 24510.3)

Lead `Takeover*_Count`, Case `Rueckruf_Gewuenschdt`/`Rueckruf_Termin`, `Open_Lead_Limit*`
(Discount_Request__c, Discount_Delegation__c, Discount_Approval_Config__c: keine Treffer),
Opportunity `Is*_Inactive`. Prod laut 24509: **ebenfalls nicht vorhanden** → nur Doku,
keine Löschaktion. (Opportunity `Is_Inactive__c` ist laut 24509 ein ANDERES, releasedes Feld
aus SCRUM-388 — „Is*_Inactive"-Kandidaten sind keine Treffer.)

### 4d. Bestehen bleiben (auf master, keine Kandidaten)

Account.Is_Inactive__c (Prod: vorhanden, released 388 — 24509), Account.Wartungsvertrag_Active__c,
Contact.Rueckruf_Zeitfenster__c (Prod: vorhanden — 24509 „nicht anfassen"),
Opportunity.Rueckruf_am__c / Rueckruf_desired__c / Inactive_Days__c (Prod: vorhanden — 24509),
Opportunity.TestFeld__c (steht NICHT auf der Ticket-Liste — unberührt gelassen),
Account.Contacts_Without_Mark__c + 453-Aggregat-Felder.

## 5. Prod

**In Prod wird nichts gelöscht** (Ticket-Regel, wörtlich). Prod-Existenzliste: **geliefert**
(DevOps, Kommentar 24509, read-only, Befehle dort dokumentiert) — Prod-Spalten oben gefüllt.
Zusätzlich aus 24509: die 6 master-Testklassen mit CasePriorityTrigger-Bezug sind alle in Prod
present (nicht antasten); SCRUM382CustomerSinceDaysTest + FlsTest nicht verwechseln.

## 6. Mechanik (ausgeführt; Abweichungen in §7)

Reihenfolge (PO 24510.1 = Inventory §6, Abhängigkeiten) — vollständig ausgeführt:
1. `CasePriorityTrigger` — Tooling API DELETE ✓
2. `SCRUM333_VIP_Customer` (Apex DML, **PSA zuerst**) → dann `Account.VIP_Customer__c` (User-UI ✓)
3. `SCRUM329_Testfeld2008` (Apex DML, PSA zuerst) → dann `Contact.Testfeld2008__c` (User-UI ✓)
4. `Opportunity.MeinNeuesFeld__c` (User-UI ✓, unabhängig)
5. Die 6 Klassen — Tooling API DELETE ✓

Feld-Löschung via destructiveChanges-Manifest → **durch User-Deny-Regel gesperrt** →
PO-Schritt 5: Löschstück `manifest/scr517-p5-drop-fields.xml` an User → **User ausgeführt (UI), verifiziert (§7).**

## 7. Ausführungsprotokoll 09.12. (Developer-Agent, Test-Org)

Gemessen/ausgeführt in PO-Reihenfolge, jeder Schritt mit Read-back:

1. **CasePriorityTrigger** gelöscht: `sf data delete record -s ApexTrigger -i 01qWU000009y7npYAA -t`
   → „Successfully deleted"; ApexTrigger-Query → **0 Zeilen**.
   (Erstversuch mit `--no-prompt` fehlgeschlagen — Flag existiert nicht; ohne Flag funktioniert.)
2. **PSA + PS gelöscht:** Apex DML via `sf apex run` (Snippet: PSA-Zeilen zu
   `0PSWU00000VSTW04AP`/`0PSWU00000VaeDB4AZ` löschen, dann die 2 PS). Erster Versuch ohne PSA
   → `DEPENDENCY_EXISTS`. Zweiter Versuch (PSA zuerst) → Erfolg; Verify:
   PermissionSet-Query → **0 Zeilen**, PermissionSetAssignment-Query → **0 Zeilen**.
3. **6 Klassen gelöscht:** je `sf data delete record -s ApexClass -i <id> -t` → 6× „Successfully
   deleted"; ApexClass-Query über alle 6 Namen → **0 Zeilen**.
4. **Felder (3):** Tooling-DELETE-Probe → `INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY`;
   FieldDefinition-Ids in dieser Org maskiert (Platzhalter-Id-Spalte). → **User-Löschstück**
   `manifest/scr517-p5-drop-fields.xml` committed (PO-Schritt 5). **User hat gelöscht
   (09.12., UI):** Verify FieldDefinition-Query ×3 → **je 0 Zeilen**.
5. **Master-Testklassen nach Trigger-Löschung (PO Schritt 4):** 6 Klassen, RunSpecifiedTests
   (`--tests` pro Klasse wiederholt) → **46/46 PASS**, 103.8 s, Outcome Passed.
6. **fls-check.sh ×3 für die 3 Felder (PO Schritt 4):** je „1. Existenz NEIN — nicht in dieser
   Org deployt. URTEIL: Das Feld fehlt wirklich." ✓ (09.12.)

**Abschluss (09.12.):** Alle P5-Schritte ausgeführt + verifiziert. Final-Branch
`feature/SCRUM-517-p5-cleanup` von `origin/master`/5c533ed (PR #249 squash-gemergt; Alt-Branch
ohne Force-Push nicht fortsetzbar — Force-Push unter User-Deny-Regel), **PR #250**, volle CI →
Handoff an Review (architect-agent).