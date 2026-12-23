@isTest
private class Probe555Share {
    @TestSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>{
            new User(ProfileId = p.Id, LastName = 'ProbeRep', Alias = 'p55rep',
                Email = 'p55rep@probe.invalid', Username = 'p55rep@probe.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'),
            new User(ProfileId = p.Id, LastName = 'ProbeOwn', Alias = 'p55own',
                Email = 'p55own@probe.invalid', Username = 'p55own@probe.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'),
            new User(ProfileId = p.Id, LastName = 'ProbeRdo', Alias = 'p55rdo',
                Email = 'p55rdo@probe.invalid', Username = 'p55rdo@probe.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles')
        };
        insert users;
        Map<String, Id> ids = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User WHERE Username LIKE 'p55%']) {
            ids.put(u.Username, u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name LIKE 'SCRUM555%']) {
            psIds.put(ps.Name, ps.Id);
        }
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = ids.get('p55rep@probe.invalid'), PermissionSetId = psIds.get('SCRUM555_Referenz_Read')),
            new PermissionSetAssignment(AssigneeId = ids.get('p55rep@probe.invalid'), PermissionSetId = psIds.get('SCRUM555_Referenz_Set')),
            new PermissionSetAssignment(AssigneeId = ids.get('p55own@probe.invalid'), PermissionSetId = psIds.get('SCRUM555_Referenz_Read')),
            new PermissionSetAssignment(AssigneeId = ids.get('p55own@probe.invalid'), PermissionSetId = psIds.get('SCRUM555_Referenz_Set')),
            new PermissionSetAssignment(AssigneeId = ids.get('p55rdo@probe.invalid'), PermissionSetId = psIds.get('SCRUM555_Referenz_Read'))
        };
    }

    @isTest
    static void probeShares() {
        User rep = [SELECT Id FROM User WHERE Username = 'p55rep@probe.invalid' LIMIT 1];
        User own = [SELECT Id FROM User WHERE Username = 'p55own@probe.invalid' LIMIT 1];
        Account a = new Account(Name = 'Probe 555', Industry = 'Electronics', OwnerId = own.Id,
            Ist_Referenzkunde__c = true, Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6));
        insert a;
        Opportunity o = new Opportunity(Name = 'Probe opp', AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        System.runAs(rep) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        String dump = '';
        for (Referenzanfrage__Share s : [SELECT ParentId, UserOrGroupId, AccessLevel, RowCause
                                         FROM Referenzanfrage__Share WHERE ParentId = :reqId]) {
            dump += 'SHARE[' + s.UserOrGroupId + '/' + s.AccessLevel + '/' + s.RowCause + '] ';
        }
        // Absichtlicher Fehlschlag als Dump-Kanal (Test-Result-Message):
        System.assertEquals(1, [SELECT COUNT() FROM Referenzanfrage__Share WHERE ParentId = :reqId],
            'PROBE DUMP: ' + dump + ' REPOWN=' + [SELECT OwnerId FROM Referenzanfrage__c WHERE Id = :reqId].OwnerId
            + ' ACCOWN=' + own.Id + ' REP=' + rep.Id);
    }

    @isTest
    static void probeFlsVarianten() {
        User rep = [SELECT Id FROM User WHERE Username = 'p55rep@probe.invalid' LIMIT 1];
        User own = [SELECT Id FROM User WHERE Username = 'p55own@probe.invalid' LIMIT 1];
        Account a = new Account(Name = 'Probe 555b', Industry = 'Electronics', OwnerId = own.Id,
            Ist_Referenzkunde__c = true, Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6),
            Ansprechpartner_Name__c = 'Erika');
        insert a;
        String dump = '';
        System.runAs(rep) {
            dump += 'DESC=' + Account.Ansprechpartner_Name__c.getDescribe().isAccessible() + ' ';
            try {
                Account x = [SELECT Ansprechpartner_Name__c FROM Account WHERE Id = :a.Id LIMIT 1];
                dump += 'DIRECT=' + x.Ansprechpartner_Name__c + ' ';
            } catch (Exception e) { dump += 'DIRECT_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, 60) + ' '; }
            try {
                List<Account> y = [SELECT Ansprechpartner_Name__c FROM Account WHERE Id = :a.Id];
                dump += 'DIRECTLIST=' + y.size() + ' ';
            } catch (Exception e) { dump += 'DIRECTLIST_ERR=' + e.getTypeName() + ' '; }
        }
        System.assertEquals('OK', 'PROBE2: ' + dump, 'immer Fehlschlag als Dump');
    }

    @isTest
    static void probeRelPath() {
        User rep = [SELECT Id FROM User WHERE Username = 'p55rep@probe.invalid' LIMIT 1];
        User own = [SELECT Id FROM User WHERE Username = 'p55own@probe.invalid' LIMIT 1];
        Account a = new Account(Name = 'Probe 555c', Industry = 'Electronics', OwnerId = own.Id,
            Ist_Referenzkunde__c = true, Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6),
            Ansprechpartner_Name__c = 'Erika');
        insert a;
        Opportunity o = new Opportunity(Name = 'Probe rel opp', AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        System.runAs(rep) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        String dump = '';
        System.runAs(rep) {
            try {
                List<Referenzanfrage__c> z = [SELECT Id, Account__r.Name,
                    Account__r.Ansprechpartner_Name__c FROM Referenzanfrage__c];
                dump += 'REL=' + z.size() + '/' + (z.isEmpty() ? '-' : z[0].Account__r.Ansprechpartner_Name__c) + ' ';
            } catch (Exception e) {
                dump += 'REL_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(80, e.getMessage().length())) + ' ';
            }
        }
        System.assertEquals('OK', 'PROBE3: ' + dump, 'immer Fehlschlag als Dump');
    }

    @isTest
    static void probeWithoutSharing() {
        User rep = [SELECT Id FROM User WHERE Username = 'p55rep@probe.invalid' LIMIT 1];
        User own = [SELECT Id FROM User WHERE Username = 'p55own@probe.invalid' LIMIT 1];
        Account a = new Account(Name = 'Probe 555d', Industry = 'Electronics', OwnerId = own.Id,
            Ist_Referenzkunde__c = true, Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6),
            Ansprechpartner_Name__c = 'Erika');
        insert a;
        Opportunity o = new Opportunity(Name = 'Probe ws opp', AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        System.runAs(rep) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        String dump = '';
        System.runAs(rep) {
            try {
                dump += 'WS=' + ProbeWS.queryContact(a.Id, rep.Id) + ' ';
            } catch (Exception e) {
                dump += 'WS_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(90, e.getMessage().length()));
            }
        }
        System.assertEquals('OK', 'PROBE4: ' + dump, 'immer Fehlschlag als Dump');
    }

    @isTest
    static void probeFremdReadonly() {
        // p55rdo (nur Read-PS) kommt aus dem @testSetup — im Test-Runner ist
        // Setup- und Non-Setup-DML in EINER Transaktion verboten (gemessen).
        User readonly = [SELECT Id FROM User WHERE Username = 'p55rdo@probe.invalid' LIMIT 1];
        User own = [SELECT Id FROM User WHERE Username = 'p55own@probe.invalid' LIMIT 1];
        User rep = [SELECT Id FROM User WHERE Username = 'p55rep@probe.invalid' LIMIT 1];
        Account a = new Account(Name = 'Probe 555e', Industry = 'Electronics', OwnerId = own.Id,
            Ist_Referenzkunde__c = true, Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6),
            Ansprechpartner_Name__c = 'Erika');
        insert a;
        Opportunity o = new Opportunity(Name = 'Probe fremd opp', AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        System.runAs(rep) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        String dump2 = '';
        System.runAs(readonly) {
            // (1) WITH-sharing-Kontext (Test-Klasse-Gleichnis):
            try {
                Referenzanfrage__c r = [SELECT Id, OwnerId, Status__c, Account__c
                                        FROM Referenzanfrage__c WHERE Id = :reqId LIMIT 1];
                dump2 += 'SAME_OK=' + r.Status__c + ' ';
            } catch (Exception e) {
                dump2 += 'SAME_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(60, e.getMessage().length())) + ' ';
            }
            // (2) WITHOUT-sharing-Kontext (ProbeWS = Controller-Gleichnis):
            dump2 += '| WS=' + ProbeWS.minimalQuery(reqId) + ' ';
            // (2b) Kontrast: mit-sharing-Kontext (ProbeWSShared) unter readonly:
            dump2 += '| SHARED=' + ProbeWSShared.minimalQueryShared(reqId) + ' ';
            // (2c) WITH-sharing-Kontext direkt (Test-Klasse laeuft user-mode):
            try {
                Referenzanfrage__c r2 = [SELECT Id FROM Referenzanfrage__c
                                         WHERE Id = :reqId AND OwnerId = :readonly.Id LIMIT 1];
                dump2 += '| SELF_OK ';
            } catch (Exception e) { dump2 += '| SELF_ERR '; }
            // (3) Field-FLS unter readonly:
            dump2 += '| STATUS_FLS=' + Referenzanfrage__c.Status__c.getDescribe().isAccessible()
                   + ' ACC_FLS=' + Referenzanfrage__c.Account__c.getDescribe().isAccessible();
        }
        System.assertEquals('OK', 'PROBE6: ' + dump2, 'immer Fehlschlag als Dump');
    }
}
