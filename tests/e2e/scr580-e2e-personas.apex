// SCRUM-580 PERSONAS (Tester) -- NUR Setup-DML (MIXED_DML-Trennung:
// User/PSA in eigenem Skript vor der Business-Fixtur).
// t580neg: ohne PS (Verweigerung-Pfad des Controller-Gates)
// t580pvi: 575-Viewer-PS (FLS-Pfad: Qualification read -> Spalten-Gates)
Id pviPsId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM575_Booking_Viewer' LIMIT 1].Id;

for (String tag : new List<String>{'neg', 'pvi'}) {
    User vorhanden = null;
    for (User cand : [SELECT Id, LastName FROM User WHERE LastName = 'Res580T' + tag LIMIT 1]) {
        vorhanden = cand;
    }
    if (vorhanden == null) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        vorhanden = new User(
            ProfileId = p.Id,
            LastName = 'Res580T' + tag,
            Alias = ('t580' + tag).length() > 8 ? ('t580' + tag).substring(0, 8) : ('t580' + tag),
            Email = 't580' + tag + '@example.invalid',
            Username = 't580' + tag + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert vorhanden;
        System.debug('580_USER_ANGELEGT|' + tag + '|' + vorhanden.Id);
    } else {
        System.debug('580_USER_VORHANDEN|' + tag + '|' + vorhanden.Id);
    }
    if (tag == 'pvi') {
        Integer best = [SELECT COUNT() FROM PermissionSetAssignment
                        WHERE AssigneeId = :vorhanden.Id AND PermissionSetId = :pviPsId];
        if (best == 0) {
            insert new PermissionSetAssignment(AssigneeId = vorhanden.Id, PermissionSetId = pviPsId);
            System.debug('580_PSA_ZUGEWEISEN|pvi');
        } else {
            System.debug('580_PSA_VORHANDEN|pvi');
        }
    }
}
System.debug('DONE580_PERSONAS');