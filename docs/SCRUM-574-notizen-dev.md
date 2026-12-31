# SCRUM-574 Notizen (developer-agent)

- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-574, Branch feature/SCRUM-574-course-catalogue (von origin/master 36b235b, Design-Commit 774dd37).
- Base-Ticketstand: SCRUM-574 assignee developer-agent, Status "In Bearbeitung", Sprint 101 aktiv (read-back 31.12.2026).
- Design-Doc: docs/SCRUM-574-design.md (verbindlich). Architekt-Notizen: docs/SCRUM-574-notizen.md.
- Phase 1 (Objekte/Felder/VRs) deployed 31.12.2026 in Test-Org (manifest/scr574-phase1-objects.xml, NoTestRun).
- Dry-run-Befunde Phase 1 (gemessen, alle gefixt):
  - CustomObject OHNE nameField wird abgelehnt -> Course_Date__c bekam AutoNumber CRSD-{0000}.
  - Required-Lookup auf User/Product2: deleteConstraint Required ist ein Catch-22
    (required ohne Constraint = Ablehnung; mit Constraint auf User/Product2 = Ablehnung).
    Haus-Pattern SCRUM-564 (Delivered_Device__c.Product__c): required=false in Metadaten,
    Pflicht-Check im Apex-Guard (CourseJunctionGuard wirft AuraHandledException).
  - sharingModel Read auf Objekt mit MasterDetail-Feld = Ablehnung -> Course_Date__c,
    Course_Trainer__c, Course_Device_Model__c auf ControlledByParent (erben Read von Course__c).
- Absence__c-Felder (describe Test-Org): Absent_User__c/Start__c/End__c/Deputy__c alle nillable
  (required=false) -> fieldPermissions-Eintraege in PS zulaessig (nicht required-befreit).
- SCRUM457_AbsenceWrite existiert in Test-Org (fuer Absence__c-Seeds im Test, Haus 565/536/488).
- PS-Design-Abweichung zum Design-Doc: Junction-Lookups (Course_Trainer__c.Trainer__c,
  Course_Device_Model__c.Product__c) sind in Metadaten NICHT required (siehe oben) ->
  brauchen daher FLS-Eintraege in beiden PS (Management editable, Viewer readable).
- Test-Klasse: SCRUM574_CourseCatalogueTest (12 Methoden). Hauspattern 565: Setup-DML
  (User/PSA) ausserhalb runAs, Business-DML innerhalb; startTest/stopTest nur in der
  Bulk-Methode; Username = Zeitstempel + seq (Kollisions-Schutz bei 2 mkUser in derselben ms).
- Deploy-Reihenfolge: Phase 2a PS (NoTestRun) -> Phase 2b Apex mit RunSpecifiedTests
  --tests SCRUM574_CourseCatalogueTest -> Phase 3 Layouts/Tabs (NoTestRun).
  Grund: Test grantet PS per Name - PS muss vor Test-Lauf existieren.
- PS-Zuweisung nach Deploy: devops-agent@cline.de + Meerwais Osmani (beide), Read-back
  ueber PermissionSetAssignment + fls-check.sh.
- Org-Schritt fuer DevOps beim Release: Lightning-Seiten-Platzierung (App Builder) -
  liegt nicht in der Quelle (Design-Befund).