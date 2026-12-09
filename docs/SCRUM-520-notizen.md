# SCRUM-520 — Developer-Notizen

Design-Doc: docs/SCRUM-520-design.md (Architect, Commit e075fd2, remote-verifiziert).
Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scrum-520, Branch feature/SCRUM-520-renewal-reminders.

## Befunde / Stand
- Ticket SCRUM-520: Assignee developer-agent, Status "In Bearbeitung" (= Implementierung) — ok ab Start.
- 4 neue Felder: Contract_End_Date__c (Date), Renewal_Source__c (Lookup Opportunity, relName Renewals), Is_Renewal__c (Checkbox), Renewal_Due_90D__c (Formula-Checkbox).
- Klassen: SCRUM520RenewalRebuilder (public with sharing, apiVersion 67.0), SCRUM520RenewalScheduler (dünn, 417-Muster). JEWEILS .cls-meta.xml nötig (Memory: ohne Meta überspringt Deploy die Klasse).
- Report: reports/Sales/SCRUM520_Renewals_Due_90D.report-meta.xml — Shape = SCRUM467_Offer_Renewals_Due_14D (467-proven Tokens: OPPORTUNITY_NAME, ACCOUNT_NAME, FULL_NAME, AMOUNT, STAGE_NAME; scope team; Gate-Field-Filter; groupingsDown Contract_End_Date__c Asc; Grouping-Feld NICHT in columns).
- 3 PS: SCRUM520_Renewal_Rep (Contract_End_Date Edit + rest Read), SCRUM520_Renewal_Manager (4 Read), SCRUM520_Renewal_Write (3 Mechanismus-Felder Edit + Gate Read). PS ohne object-level userPermissions.
- Assignment Pflicht: Rep+Manager+Write an CLI-Target-User UND menschlichen Test-Account (wer lese ich aus), Write zusätzlich an Scheduler-User; Read-back PermissionSetAssignment + Feld über echte Session.
- Layout: nur Classic-Delta auf master-Basis (B10), nie Org-Retrieve committen.
- Tests: SCRUM520RenewalTest (AC1-4/6, Bulk 200), SCRUM520RenewalFlsTest (getDescribe-Assert unter runAs, NICHT try/catch).
- FLS-Gate (SCRUM-442-Regel): jede Testklasse, die neue Felder anfasst, muss System.runAs containern; Business-DML/SOQL inner runAs(PS-User), User+PSA-Setup außerhalb; Setup-DML strikt zuerst, späterer DML unter einem statischen Closer (MIXED_DML in CI RunLocalTests).
- B9: NICHT in OpportunityRiskService.userEditedRecord() registrieren (Regressionstest wie 505).
- Org-Schritte (DevOps, im Handoff benennen): System.schedule('SCRUM-520 Renewal','0 30 3 * * ?', new SCRUM520RenewalScheduler()), Report-Level-Sharing, Lightning-Layout-Platzierung.
- Test-Org hat keine Rollen (B4) → AC5 nur User-Scope verifizierbar — im Handoff benennen.