# SCRUM-509 — Architekten-Notizen (Befunde, die den Kontext überleben)

Stand 2026-12-06, alle Messungen gegen Test-Org / origin/master @ 16ede85.

## Gemessene Org-Fakten (2026-12-06)

- `SELECT Id,Name,DeveloperName,ParentRoleId FROM UserRole` → 18 Rollen, Hierarchie: Sales Teams → Director Direct/Channel → VP North American Sales → SVP Sales & Marketing → CEO. **Keine Rolle „Head of Sales"**; O-1 bleibt offen, Design hält Level2 als Config-User-Lookup.
- `Group WHERE Type='PublicGroup'` → **0 Datensätze**. Sharing-Rules hätten manuelle Gruppenpflege gebraucht → Entscheidung: Apex-managed Sharing + PS viewAllRecords (Design §Sharing).
- `UserRole` hat keine Spalte `Title` (SOQL-Fehler „No such column"), Parent-Relationship nicht über `.Name` querybar (nur ParentRoleId als Id).
- Shared Checkout steht auf `feature/SCRUM-424-first-response` mit modifyierten SCRUM365-Testklassen — **nicht angefasst**; Design-Arbeit läuft im Worktree `FirstSalesforceProject-509` auf Branch `feature/SCRUM-509-discount-approval` von origin/master.

## Repo-Befunde (origin/master, nicht der getrackte Checkout!)

- Der getrackte Checkout zeigt nur 6 Opportunity-Felder — origin/master hat 50+. **Immer gegen origin/master lesen** (git fetch + git ls-tree/show).
- SCRUM-445 (Commit 2696e6c, released) ist die Discount-Basis: 8 Opportunity-Felder (Discount_in_Pct__c, Discount_Approval__c Pending/Approved/Rejected, Approval_Requested_On__c, Approved_Discount_Value__c, Approval_Decided_By__c/On__c, Rejection_Reason__c, Approval_Waiting_Days__c-Formel), CMOM DiscountApprovalManager__c (Rep__c→Manager__c), DiscountApprovalTrigger+Handler (Threshold **hartkodiert 15**, 188 Zeilen)+Queueable-Notification (FeedItem), ValRules Discount_Hard_Cap_25 + No_Won_Without_Approval (15 % in Formel), ListView Discount_Approval_Waiting, 7 PS SCRUM445_*.
- 445-Design-Doku: docs/SCRUM-445-design.md — gemessene Pitfalls dort gültig: enum ist `DateTime`, Lookup braucht `<required>false</required>`, Picklist braucht valueSetDefinition, cls-meta `<status>Active</status>`, apiVersion 67.0, Percent-Formeln nutzen **Fractions** (0.15 nicht 15) — gemessen per Binary-Probe.
- 445-Notizen: docs/SCRUM-445-notizen-dev.md (Deploy-Reihenfolge, Mixed-DML beide Richtungen, PS-Read-back).

## Design-Entscheidungen (Kurzfassung, Details im Design-Doc)

- Apex, kein Flow; 445 wird erweitert (gleicher Trigger-Pfad), ValRule No_Won_Without_Approval deaktiviert (Kann keine Config lesen), Hard_Cap_25 bleibt.
- Config als Custom Object (Config-Singleton + Policy-Bänder), nicht CMDT (FLS/Profile-Problem, Formeln lesen beides nicht).
- Historie: eigenes Objekt + Guard-Trigger (addError für alle) + FLS ohne Edit/Delete. Field History Tracking unbraidbar für AC11.
- Antrag: Lookup→Opportunity (nicht Master-Detail, Audit überleben), Owner=Rep, Apex-managed Shares für Approver, PS viewAllRecords für Finance/SalesOps.
- Write-PS (`SCRUM509_DiscountApproval_Write`) nach house-505-Regle für alle drei Write-Pfade; Share-Insert in allen Pfaden proben.
- Eskalation: Scheduler+Batch (house OpportunityOverdueScheduler), Mo–Fr ohne Feiertage, CronTrigger in Test-Org nicht querybar → Evidenz = System.schedule + AsyncApexJob.
