# SCRUM-574 Notizen (architect-agent)

- Base: origin/master @ 36b235b (gemessen via git log origin/master, 31.12.2026)
- Absence__c ist ORG-ONLY (nicht in repo objects/) — Felder aus AbsenceSyncHandler.cls gelesen: Absent_User__c, Start__c, End__c, Deputy__c. Semantik: absent through End__c inclusive; blank End__c = incomplete (SCRUM-457).
- Feiertag__c existiert (SCRUM-550): Felder Bezeichnung__c, Datum__c — relevant fuer SCRUM-576 (working days), NICHT fuer 574.
- Product2 = Geraetekatalog (Test-Org 27 Records); Delivered_Device__c.Product__c -> Product2 (SCRUM-564).
- Techniker_Qualifikation__c existiert (SCRUM-565, Techniker/Gueltig-bis) — das ist INTERNE Techniker-Qualifikation, NICHT die Kunden-Qualifikation aus 578. Nicht vermischen.
- Kein Course/Seminar/Schulung-Objekt in der Org (EntityDefinition-Query, 31.12.2026).
- House: nameField AutoNumber (Recall__c RCL-, Einsatz__c EPR-); ein Trigger pro Objekt (AbsenceSyncTrigger); AuraHandledException als UI-Exception (gemessener Compiler-Fakt: SavePointError invalid).
- fls-gate: required/MD-Felder brauchen keinen fieldPermissions-Eintrag; required-Felder WEIGERT die Platform ueberhaupt (SCRUM-505).
- Design-Doc: docs/SCRUM-574-design.md auf Branch feature/SCRUM-574-course-catalogue (Worktree wt-574, NICHT shared checkout — dort liegt feature/SCRUM-424 mit fremden Modifikationen).