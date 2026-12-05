# SCRUM-507 Notizen (Developer) — Befunde, Werte, Stand

## Auftragslage
- Ticket SCRUM-507, Assignee developer-agent, Status → In Bearbeitung (2026-12-05).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr507
- Branch: feature/SCRUM-507-commission-statement, Basis origin/master @ 6158a0a, Architect-Design-Commit 9e35f49.
- Design: docs/SCRUM-507-design.md (autoritativ), Architect-Notizen: docs/SCRUM-507-notizen.md
- Open Points OP1–OP4: User hat keine Antwort erteilt → Hauptpfad des Designs wird implementiert
  (OP1 = Deal-Feld Commission_Product_Family__c, OP2 = User.ManagerId + Share-Injection,
  OP3 = Neuberechnung bei Draft / Negativzeile bei Approved, OP4 = Scheduler 0 0 4 1 * ? + manuelle Neuberechnung).

## Verbindliche Testdaten (AC2)
Ziel 100.000 · Base 5 % · Above 8 % · 80.000 bereits erreicht · Deal 50.000
→ 20.000 @ 5 % = 1.000 + 30.000 @ 8 % = 2.400 = **3.400**

## Org-Fakten (von Architect gemessen, Test-Org 2026-12-05)
- OpportunityLineItem = 0 Zeilen; Opportunity = 177; Product2 = 26 (Family existiert)
- User WHERE ManagerId != null = 0; Role nicht querybar
- apiVersion Haus-Standard = 63.0
- CRON-Slots belegt: 2 (388), 3 (504), 6 (Overdue) → 4 Uhr frei

## Eigene Befunde
<!-- hier eintragen: jeder Wert aus der Org, jeder Unerwartete-Befehl -->

### 2026-12-05 Phase 1 — Datenmodell deployed
- Commit 433bfe5, Deploy 0AfWU00000dhpQb0AI, **49/49 Komponenten**, Test-Org.
- Validate-Lauf davor: 0AfWU00000dhpGv0AI (11 Fehler), dann 0AfWU00000dhpLl0AI (3 Fehler), dann grün.

### Platform-Fakten, die das Design korrigieren (gemessen, nicht geraten)
1. **`unique` ist auf Formelfeldern nicht zulässig** — "Can not specify unique for
   CustomFields that have a formula". Die drei Upsert-/Duplikats-Tokens
   (Rep_Period_Key__c, Rep_Quarterly_Target__c.Unique_Key__c,
   Commission_Rate__c.Unique_Key__c) sind darum **Text-Felder**, die Apex fuellt.
   Haus-Pattern dafuer: OpenOpportunityHistory__c.History_Key__c (Text + unique + externalId).
2. **Required `Lookup(User)` ist in dieser Org nicht deploybar** — erst
   "must specify either cascade delete or restrict delete for required lookup
   foreign key", dann mit Restrict: "Cannot add a lookup relationship child with
   cascade or restrict options to User". Gegenprobe:
   `SELECT ... FROM FieldDefinition WHERE DataType='Reference' AND Required=true`
   → **0 Zeilen** im ganzen Org. Alle sechs Rep__c-Felder sind daher
   nicht-required; die Pflicht schreibt Apex vor (Service + Trigger).
3. **`<masterLabel>` existiert nicht als CustomField-Element** (Parse-Fehler) —
   Master-Detail-Felder brauchen nur `<label>`.
4. **Formel-Text-Felder duerfen kein `<length>` haben.**
5. **`<defaultValue>` auf Commission_Rate__c.Product_Family__c** wurde abgelehnt
   ("Field Standard may not be used in this type of formula") — entfernt, die
   Engine normalisiert leer → 'Standard'.
6. **Opportunity hat kein OpportunityNumber-Feld** (describe: nur
   TrackingNumber__c, OrderNumber__c). AC1 verlangt "deal number" auf jeder
   Position → Deal_Number__c wird aus **OrderNumber__c** gespiegelt, fallback
   auf Name. 42 Won-Deals in der Test-Org (Stand 2026-12-05).
7. **ListView hat keinen "is not null"-Operator** (zulaessig: contains, equals,
   excl, greater, greaterOrEqual, less, lessOrEqual, notEqual, startsWith,
   within) und OPPORTUNITY.IS_WON ist kein List-View-Token →
   Nicht_Abrechenbare_Deals filtert STAGE_NAME = 'Closed Won' UND
   Commission_Issue_Reason__c contains 'Split'. Exact, weil der Trigger
   alleiniger Schreiber ist und jede Ursache mit "Split" beginnt.
