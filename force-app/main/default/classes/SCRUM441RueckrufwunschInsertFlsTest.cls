/**
 * [SCRUM-441] K4 — negative access at INSERT (no Permission Set change).
 *
 * House rule: every Done needs a negative test against a restricted user. Here
 * nothing is granted to the fixture user: SCRUM440_Rueckrufwunsch stays the ONLY
 * Permission Set for the two fields, so the negative is the DEFAULT profile.
 *
 * A Permission Set can grant, never revoke — if the org auto-granted the fields
 * to the Standard User profile, this test goes red and that is an org finding the
 * Developer reports, not a code bug (house SCRUM-430 lesson).
 *
 * Criterion K4: a Standard User WITHOUT SCRUM440_Rueckrufwunsch cannot set the
 * checkbox at insert — the save is rejected AND no callback Task exists for it.
 */
@isTest
private class SCRUM441RueckrufwunschInsertFlsTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'Fls441',
            Alias             = 'f441' + tag,
            Email             = 'f441' + tag + '@example.invalid',
            Username          = 'f441' + tag + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    /** Vorbedingung: the negative must fail for the FIELD reason, not the OBJECT reason. */
    @isTest
    static void precondition_opportunityReadable() {
        User u = mkUser('pre');
        Boolean readable = false;
        System.runAs(u) {
            readable = Opportunity.SObjectType.getDescribe().isAccessible();
        }
        System.assert(readable,
            'Vorbedingung: Standard-User must have object-level Opportunity access, ' +
            'otherwise a red negative would come from the wrong cause.');
    }

    /** K4 NEGATIV: without the PS the two fields are invisible. */
    @isTest
    static void withoutPS_checkboxInvisible() {
        User u = mkUser('neg');
        Boolean desiredVisible = true;
        Boolean dateVisible = true;
        System.runAs(u) {
            desiredVisible = Opportunity.Rueckruf_desired__c.getDescribe().isAccessible();
            dateVisible = Opportunity.Rueckruf_am__c.getDescribe().isAccessible();
        }
        System.assertEquals(false, desiredVisible, 'K4: Rueckruf_desired__c must be invisible without the PS');
        System.assertEquals(false, dateVisible, 'K4: Rueckruf_am__c must be invisible without the PS');
    }

    /** K4 NEGATIV + measured count: the insert is rejected AND no Task exists. */
    @isTest
    static void withoutPS_insertWithCheckbox_rejectedAndNoTask() {
        User u = mkUser('rej');   // User.Alias max 8 chars (measured)
        Boolean rejected = false;
        String why = '';
        System.runAs(u) {
            try {
                Account a = new Account(Name = 'V441 K4 negative');
                insert a;
                Opportunity o = new Opportunity(
                    Name                = 'V441 k4 negative',
                    AccountId           = a.Id,
                    StageName           = 'Prospecting',
                    CloseDate           = Date.today().addMonths(3),
                    Rueckruf_desired__c = true,
                    Rueckruf_am__c      = Datetime.now().addDays(2)
                );
                insert o;
            } catch (Exception e) {
                rejected = true;
                why = e.getMessage();
            }
        }
        System.assert(rejected,
            'K4: a Standard User without SCRUM440_Rueckrufwunsch must not be able to set the ' +
            'checkbox at insert; the save must be rejected.');
        System.debug('K4 rejection reason (measured): ' + why);

        List<Task> tasks = [SELECT Id, Subject FROM Task WHERE Subject LIKE 'Rückruf: V441 k4 negative%'];
        System.assertEquals(0, tasks.size(),
            'K4 MEASURED COUNT: the rejected insert created no callback Task (0)');
    }

    /** K4 POSITIV: with the PS the checkbox insert works and the Task exists. */
    @isTest
    static void withPS_insertWithCheckbox_createsTask() {
        User u = mkUser('pos');
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM440_Rueckrufwunsch' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);

        Boolean writable = false;
        System.runAs(u) {
            writable = Opportunity.Rueckruf_desired__c.getDescribe().isUpdateable();
        }
        System.assert(writable, 'K4: with the PS Rueckruf_desired__c must be writable');

        Id oppId = null;
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K4 positive');
            insert a;
            Opportunity o = new Opportunity(
                Name                = 'V441 k4 positive',
                AccountId           = a.Id,
                StageName           = 'Prospecting',
                CloseDate           = Date.today().addMonths(3),
                Rueckruf_desired__c = true,
                Rueckruf_am__c      = Datetime.now().addDays(2)
            );
            insert o;
            oppId = o.Id;
        }
        List<Task> tasks = [SELECT Id, Subject, Status FROM Task
                            WHERE WhatId = :oppId AND Subject LIKE 'Rückruf:%'];
        System.assertEquals(1, tasks.size(), 'K4: with the PS the insert produced exactly one callback Task');
        System.assertEquals('Not Started', tasks[0].Status, 'K4: Task open (Not Started)');
    }
}
