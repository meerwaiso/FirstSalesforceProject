# SCRUM-517 Paket 5 — Test-Org-Bereinigung: Inventory

**Stand:** 2026-12-09, Developer-Agent. **Status: Löschungen AUSGEFÜHRT-NEIN.**
ADR-0/PO-Regel: Löschung erst nach **DevOps-Prod-Existenzliste** (in dieser Session kein
`message_agent` verfügbar — im Ticket notiert). **In Prod wird nichts gelöscht** (Ticket-Regel).
Repo-Seite (master) ist vollständig gemessen; Org-Seite (Test-Org) am 2026-12-09.

Spalten gemäß ADR-5: Artifact / Test-Org / Prod / master / Entscheidung / Beleg.

---

## 1. Apex-Klassen (6) — Löschkandidaten bestätigt (Prod-Spalte offen)

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| SCRUM382CustomerSinceDaysVisibilityTest | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query 2026-12-09; `ls classes` (nur FlsTest/Test vorhanden) |
| SCRUM410TesterVerificationTest | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query; kein master-Treffer |
| SCRUM438SLAPauseTest | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query; `ls` zeigt nur SLATest/SLAFlsTest |
| SCRUM438SLAScaleTest | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query; dito |
| SCRUM434Probe | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query; kein master-Treffer |
| DevOpsFieldCheck341 | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query; kein master-Treffer |

**Master-Code-Nutzung:** grep über classes/triggers/permissionsets/flows der 6 Namen →
**null Funktionstreffer** (keine Referenz irgendwo).

## 2. Trigger CasePriorityTrigger — löschbar, Defekt-Beleg

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| CasePriorityTrigger | existiert | OFFEN | fehlt | löschen nach Prod-Liste | Tooling-Query ApexTrigger; kein master-Treffer |

Master-Tests referenzieren ihn nur **kommentierend** — und zwar seinen DEFECT:
SCRUM420EscalationKundeTest L328–345 und SCRUM437ProblemSerieTest L374–388 dokumentieren
„in der ORG installierter CasePriorityTrigger wirft bei JEDEM AccountId-CaseInsert unter
runAs `Variable does not exist: tmpVar1` (buildBatchData:112, Bind an VIP_Customer__c
scheitert an FLS)" undUmgehen: Cases OHNE AccountId. **Kein Test assertet Trigger-Wirkung**
(SCRUM365OpenCasesCountTest L140 asserted Count-Inertheit, nicht Priority). Löschung lässt
alle Master-Tests grün und macht die Workarounds überflüssig.

**Abhängigkeit:** Trigger liest `Account.VIP_Customer__c` → Löschreihenfolge: erst Trigger,
dann PS SCRUM333_VIP_Customer, dann Feld (siehe §4).

## 3. Org-only Permission Sets (2) — dependencies

| Artifact | Test-Org | Prod | master | Entscheidung | Beleg |
|---|---|---|---|---|---|
| SCRUM329_Testfeld2008 | existiert | OFFEN | fehlt | löschen (mit Feld) | SOQL PermissionSet 2026-12-09; grants Contact.Testfeld2008__c |
| SCRUM333_VIP_Customer | existiert | OFFEN | fehlt | löschen (mit Feld+Trigger) | dito; grants Account.VIP_Customer__c |

Haus-Regel: **kein CLI-remove** — PS-Löschung via Apex DML (`sf apex run`, Admin).

## 4. Felder

### 4a. Löschbar (3) — existieren in Test-Org, fehlen auf master, keine master-Nutzung

| Feld | Test-Org | master | Entscheidung | Beleg |
|---|---|---|---|---|
| Contact.Testfeld2008__c | existiert | fehlt | löschen (PS-329 zuerst) | describe 2026-12-09; kein Code/Layout-Treffer |
| Opportunity.MeinNeuesFeld__c | existiert | fehlt | löschen | describe; nur Kommentar OpportunityRiskService L150 („exists only in Test-Org") |
| Account.VIP_Customer__c | existiert | fehlt | löschen (Trigger+PS-333 zuerst) | describe; nur Kommentare (Scr483 L37, SalesDepartureHandover L343, SCRUM420 L26/336); Trigger-Leser §2 |

### 4b. NICHT löschbar — Widerspruche gegen die Ticket-Regel „nicht von master-Code genutzt"

| Feld | Befund | Beleg |
|---|---|---|
| Account.Active__c | **4 master-Layouts referenzieren das Feld** | Account-Account Layout L192, Sales L70, Marketing L88, Support L52 (`<field>Active__c</field>`) |
| Account.Absence_* (8 Felder) | **master-Code nutzt 5 davon direkt** | AbsenceSyncHandler.cls + AbsenceSyncTrigger.trigger + SCRUM457AbsenceSyncTest + SCRUM488AbsenceFixtureTest; Referenzen: Absence_Start__c, Absence_End__c, Absence_Deputy__c, Absence_Deputy_Start__c, Absence_Deputy_End__c |

→ Entscheidung an PO/Architect: Ticket-Listenpunkt „Account Active" und
„Account-Absence-Felder" kollidiert mit der Ticket-Regel selbst. Bis zur Klärung: **bestehen
lassen.** (Die fehlende Feld-Metadaten-Source ist die im Design genannte
Source-Control-Lücke — ein separates Quelle-nachziehen, keine Löschung.)

### 4c. Nicht in Test-Org gefunden (2026-12-09 gemessen) — kein Löschstück

Lead `Takeover*_Count`, Case `Rueckruf_Gewuenschdt`/`Rueckruf_Termin`, `Open_Lead_Limit*`
(Discount_Request__c, Discount_Delegation__c, Discount_Approval_Config__c: keine Treffer),
Opportunity `Is*_Inactive`. Möglicherweise nur Prod vorhanden oder schon entfernt →
Prod-Spalte klärt das.

### 4d. Bestehen bleiben (auf master, keine Kandidaten)

Account.Is_Inactive__c, Account.Wartungsvertrag_Active__c, Contact.Rueckruf_Zeitfenster__c,
Opportunity.Rueckruf_am__c / Rueckruf_desired__c / Inactive_Days__c,
Opportunity.TestFeld__c (steht NICHT auf der Ticket-Liste — unberührt gelassen),
Account.Contacts_Without_Mark__c + 453-Aggregat-Felder.

## 5. Prod

**In Prod wird nichts gelöscht** (Ticket-Regel, wörtlich). Prod-Existenzliste: ausstehend bei
DevOps (`message_agent` in dieser Session nicht verfügbar). Prod-Spalte oben = OFFEN bis
die Liste da ist.

## 6. Mechanik (für die Ausführung; exakte Flags bei Ausführung via `--help` verifizieren —
„Ask the Tool")

Reihenfolge (Abhängigkeiten):
1. `CasePriorityTrigger` löschen (Tooling API DELETE, ApexTrigger).
2. `SCRUM333_VIP_Customer` löschen (Apex DML, Admin) → dann `Account.VIP_Customer__c`.
3. `SCRUM329_Testfeld2008` löschen (Apex DML) → dann `Contact.Testfeld2008__c`.
4. `Opportunity.MeinNeuesFeld__c` (unabhängig).
5. Die 6 Klassen (Tooling API DELETE, ApexClass).

Feld-Löschung via destructiveChanges-Manifest (`sf project deploy start` mit
`--post-destructive-changes`, Flag bei Ausführung verifizieren). Nach Löschung:
`scripts/fls-check.sh` für die 3 Felder (muss Abwesenheit melden) + CI RunLocalTests grün.