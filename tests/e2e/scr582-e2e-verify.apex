// SCRUM-582 VERIFY (Tester) -- Nach dem Import: 580er-Overview zaehlt
// gueltige migrierte Qualifikationen (AC3) + Shares in 578er-Form;
// abgelaufene = nur Historie (AC4). Laeuft als CLI (A-Owner, PS-Inhaber).
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
QualificationOverviewController.Overview ov =
    QualificationOverviewController.getOverview(a.Id);
System.debug('582_OV|status=' + ov.status);
for (QualificationOverviewController.ModelRow m : ov.models) {
    System.debug('582_OV_MODELL|' + m.modelName + '|head=' + m.headcount + '|gap=' + m.gapFlag);
}
// Shares der migrierten Qualifikationen (578er-Form: Manual/Read/Owner)
List<Qualification__c> mig = [SELECT Id, Contact__r.Email, Device_Model__c, Valid_Until__c,
                              Expiration_Reminded__c
                              FROM Qualification__c
                              WHERE Is_Migrated__c = true];
System.debug('582_MIG_QUALS|' + mig.size());
for (Qualification__c q : mig) {
    List<Qualification__Share> sh = [SELECT UserOrGroupId, AccessLevel, RowCause
                                     FROM Qualification__Share WHERE ParentId = :q.Id];
    String detail = '';
    for (Qualification__Share s : sh) {
        detail += s.RowCause + '/' + s.AccessLevel + '/' + s.UserOrGroupId + ' ';
    }
    System.debug('582_MIG_Q|' + q.Contact__r.Email + '|' + q.Valid_Until__c
        + '|REM=' + q.Expiration_Reminded__c + '|' + detail);
}
// Attendance-Zaehler migrierter Import (Is_Migrated)
List<Course_Attendance__c> att = [SELECT Id FROM Course_Attendance__c WHERE Is_Migrated__c = true];
System.debug('582_MIG_ATT|' + att.size());
System.debug('DONE582_VERIFY');