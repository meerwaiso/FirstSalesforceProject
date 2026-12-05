/**
 * [SCRUM-505][Developer] Stalled Deals — the permission boundary, on its own two users.
 * Shape = SCRUM477CurrentStageDaysFlsTest (482): two users created by the test,
 * each Permission Set assigned only to a user the test created, no Profile edit.
 *
 * What is asserted (design §Test plan, AC9 row):
 *   F1  the Read-PS holder READS the three Opportunity fields (SOQL + describe)
 *       and cannot write them (editable=false in the released PS; the service
 *       writes in system mode — house-proven SCRUM-436).
 *   F2  the mandatory negative for the fields: a colleague who differs ONLY in
 *       that grant does not even see Is_Stalled__c / Is_Early_Warning__c /
 *       Stage_Entry_Since__c, and a SOQL read of them is rejected.
 *   F3  the Sales-Ops-PS holder has FULL CUD on the limit object (AC4 positive
 *       path): insert, update, delete all succeed for a user created by the test.
 *   F4  AC9 negative: a user without SCRUM505_StageStallLimit cannot touch the
 *       limit object at all — describe says inaccessible and insert throws.
 *
 * Mixed DML house rule (442/467): User + PermissionSetAssignment setup DML
 * strictly first, every business DML/SOQL afterwards inside System.runAs.
 * The negatives are getDescribe().isAccessible() plus a rejected SOQL/insert —
 * never a "refused Apex update" of a field the user could write anyway.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
public class SCRUM505_StalledDealsFlsTest {

    private static User mkUser(String tag, List<String> psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr505Fls-' + tag,
            Alias = ('f505' + tag).left(8),
            Email = 'scr505fls-' + tag + '@example.invalid',
            Username = 'scr505fls-' + tag + '-' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assert(ps != null, 'precondition: Permission Set ' + psName + ' is deployed');
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    // F1 — the holder reads the three fields; nobody writes them by hand.
    @isTest
    static void readPsHolder_readsTheThreeFields_nobodyWritesThem() {
        User holder = mkUser('holder', new List<String>{ 'SCRUM505_StalledDeals_Read' });
        System.runAs(holder) {
            Opportunity fresh = new Opportunity(
                Name = 'TEST-SCRUM-505-F1',
                StageName = 'Prospecting',
                Amount = 1200.00,
                CloseDate = Date.today().addDays(25)
            );
            insert fresh;

            List<Opportunity> found = [
                SELECT Id, Stage_Entry_Since__c, Is_Stalled__c, Is_Early_Warning__c
                FROM Opportunity
                WHERE Id = :fresh.Id
            ];
            System.assertEquals(1, found.size(), 'F1: the holder reads exactly its own fixture row');
            System.assertNotEquals(null, found[0].Stage_Entry_Since__c,
                'F1: the timestamp is visible (a new open deal shows CreatedDate)');
            System.assertEquals(false, found[0].Is_Stalled__c, 'F1: a new deal is not stalled');

            System.assertEquals(true, Opportunity.Is_Stalled__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Is_Stalled__c readable');
            System.assertEquals(true, Opportunity.Is_Early_Warning__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Is_Early_Warning__c readable');
            System.assertEquals(true, Opportunity.Stage_Entry_Since__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Stage_Entry_Since__c readable');
            System.assertEquals(false, Opportunity.Is_Stalled__c.getDescribe().isUpdateable(),
                'F1: the flags are not editable by hand for a Read-only holder '
                + '(house 459: trigger/service DML runs in user mode — the Write PS '
                + 'carries the edit grant for automation/Sales-Ops, never for UI edits)');
        }
    }

    // F2 — the mandatory negative: without the Read-PS the fields are invisible.
    @isTest
    static void withoutReadPs_theThreeFieldsAreNotReadable() {
        User holder = mkUser('holder', new List<String>{ 'SCRUM505_StalledDeals_Read' });
        User blind = mkUser('blind', new List<String>());

        Id fixtureId = null;
        System.runAs(holder) {
            Opportunity fresh = new Opportunity(
                Name = 'TEST-SCRUM-505-F2',
                StageName = 'Prospecting',
                Amount = 1100.00,
                CloseDate = Date.today().addDays(25)
            );
            insert fresh;
            fixtureId = fresh.Id;
        }
        System.assertNotEquals(null, fixtureId, 'setup: the fixture exists, so a rejected read is about the field');

        boolean objectVisible = false;
        System.runAs(blind) {
            objectVisible = Opportunity.SObjectType.getDescribe().isAccessible();
        }
        System.assert(objectVisible,
            'F2 precondition: the colleague must be able to open the Opportunity — otherwise '
            + 'the asserts below would pass for the wrong reason');

        System.runAs(blind) {
            System.assertEquals(false, Opportunity.Is_Stalled__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Is_Stalled__c is not even visible on the record');
            System.assertEquals(false, Opportunity.Is_Early_Warning__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Is_Early_Warning__c is not visible');
            System.assertEquals(false, Opportunity.Stage_Entry_Since__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Stage_Entry_Since__c is not visible');

            boolean queryRejected = false;
            try {
                // Eine nackte SOQL-Anweisung ohne Zuweisung ist kein gültiger
                // Statement ("Expression cannot be a statement") — in eine Liste binden.
                List<Opportunity> blindRead =
                    [SELECT Id, Is_Stalled__c FROM Opportunity WHERE Id = :fixtureId];
                System.assert(blindRead.isEmpty() == false,
                    'F2: unreachable — the query must throw for a blind user');
            } catch (Exception e) {
                queryRejected = true;
            }
            System.assertEquals(true, queryRejected,
                'F2: SOQL served the stall flags to a colleague without the Permission Set');
        }
    }

    // F3 — the Sales-Ops-PS holder has full CUD on the limit object (AC4 positive path).
    @isTest
    static void salesOpsPsHolder_hasFullCudOnTheLimitObject() {
        // Production Sales-Ops assignment (S1) is Limit + Read + Write: inserting
        // a limit fires StageStallLimitTrigger -> recomputeForStage, whose
        // SELECT+UPDATE of the Opportunity flags runs in THIS user's mode
        // (house 459, measured: "No such column 'Is_Stalled__c'" with Limit-PS alone).
        User ops = mkUser('ops', new List<String>{ 'SCRUM505_StageStallLimit', 'SCRUM505_StalledDeals_Read', 'SCRUM505_StalledDeals_Write' });
        System.runAs(ops) {
            System.assertEquals(true, Stage_Stall_Limit__c.SObjectType.getDescribe().isAccessible(),
                'F3 precondition: the Sales-Ops-PS makes the limit object accessible');

            // Variable named limitRec: 'limit' is a RESERVED Apex identifier.
            Stage_Stall_Limit__c limitRec = new Stage_Stall_Limit__c(
                StageName__c = 'Prospecting',
                Limit_Days__c = 7
            );
            insert limitRec; // CREATE
            System.assertEquals(true, Stage_Stall_Limit__c.SObjectType.getDescribe().isCreateable(),
                'F3: create is granted');

            limitRec.Limit_Days__c = 14;
            update limitRec; // UPDATE
            List<Stage_Stall_Limit__c> found = [
                SELECT Id, StageName__c, Limit_Days__c
                FROM Stage_Stall_Limit__c
                WHERE Id = :limitRec.Id
            ];
            System.assertEquals(1, found.size(), 'F3: READ works for the holder');
            System.assertEquals(14.0, found[0].Limit_Days__c, 'F3: the holder edited the limit');

            delete limitRec; // DELETE
            List<Stage_Stall_Limit__c> afterDelete = [
                SELECT Id FROM Stage_Stall_Limit__c WHERE Id = :limitRec.Id
            ];
            System.assertEquals(0, afterDelete.size(), 'F3: the holder deleted the limit');
        }
    }

    // F4 — AC9 negative: no Sales-Ops-PS -> no CUD on the limit object, at all.
    @isTest
    static void withoutSalesOpsPs_theLimitObjectIsInaccessible() {
        User blind = mkUser('blind', new List<String>());
        System.runAs(blind) {
            System.assertEquals(false, Stage_Stall_Limit__c.SObjectType.getDescribe().isAccessible(),
                'F4/AC9: a user without SCRUM505_StageStallLimit cannot see the limit object');

            boolean insertRejected = false;
            try {
                insert new Stage_Stall_Limit__c(StageName__c = 'Prospecting', Limit_Days__c = 7);
            } catch (Exception e) {
                insertRejected = true;
            }
            System.assertEquals(true, insertRejected,
                'F4/AC9: the limit-object CREATE was served to a user without the Permission Set');
        }
    }
}
