/**
 * [SCRUM-487] AC3/AC4 · an import of several thousand leads must not fail and
 * must stay balanced (bulk).
 *
 * WHY 2000 REAL RECORDS: M15 — no test may fake a bulk insert (no loop of
 * single inserts, no hand-fed chunk). One insert statement of N records is what
 * a data import is: the trigger fires per chunk of 200 and the per-record cost
 * decides whether the import survives.
 *
 * The fixture count is injectable so the Tester can push it beyond the bulk
 * threshold without editing the class.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public class SCRUM487OwnerBulkTest {

    @Testable
    private static Integer bulk = 2000;
    @Testable
    private static String tag = null;
    @Testable
    private static List<User> reps = null;
    @Testable
    private static User fallbackUser = null;

    private static User mkTestUser(String n) {
        Account acc = new Account(Name = 'TEST-SCRUM-487-B ' + n);
        insert acc;
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            AccountId = acc.Id,
            Username = 'TEST-SCRUM-487-BU' + n,
            Email = 'dev-null@nowhere',
            Name = 'TEST-SCRUM-487 Bulk ' + n,
            IsActive = true,
            ProfileId = p.Id,
            Role = 'Programmer'
        );
        insert u;
        return u;
    }

    private static Id lookupPsId(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName + ' is deployed'
        );
        return found[0];
    }

    private static void assignPs(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = psId
        );
    }

    private static void setup(Integer repCount) {
        tag = 'TEST-SCRUM-487-BULK-'
            + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute());
        Id configSet = lookupPsId('SCRUM487_Config_Set');
        Id configRead = lookupPsId('SCRUM487_Config_Read');
        Id traceRead = lookupPsId('SCRUM487_Lead_Trace_Read');
        Id traceSystem = lookupPsId('SCRUM487_Trace_System');

        reps = new List<User>();
        for (Integer i = 0; i < repCount; i++) {
            User u = mkTestUser(tag + '-R' + i);
            reps.add(u);
            assignPs(configSet, u.Id);
            assignPs(configRead, u.Id);
            assignPs(traceRead, u.Id);
            assignPs(traceSystem, u.Id);
        }
        fallbackUser = mkTestUser(tag + '-F');
        assignPs(configSet, fallbackUser.Id);
        assignPs(configRead, fallbackUser.Id);
        assignPs(traceRead, fallbackUser.Id);
        assignPs(traceSystem, fallbackUser.Id);

        Id runner = System.user();
        assignPs(configSet, runner);
        assignPs(traceRead, runner);
        assignPs(traceSystem, runner);

        SalesRegionAssignment__c r = new SalesRegionAssignment__c(
            Region_Name__c = 'TEST-SCRUM-487-B',
            Postal_Areas__c = '94'
        );
        insert r;
        for (Integer i = 0; i < repCount; i++) {
            DiscountApprovalManager__c row = new DiscountApprovalManager__c();
            row.Rep__c = reps[i].Id;
            row.Region__c = r.Id;
            row.Rotation_Seq__c = i + 1;
            insert row;
        }
        SalesLeadFallback__c fb = new SalesLeadFallback__c(
            Fallback_User__c = fallbackUser.Id
        );
        insert fb;
    }

    @Testable
    @isTest
    static void ac03_bulk_import_never_fails() {
        setup(3);
        List<SObject> records = new List<SObject>();
        for (Integer i = 0; i < bulk; i++) {
            Lead l = new Lead(
                CompanyName = 'TEST-SCRUM-487 Bulk ' + i,
                Name = tag + ' bulk',
                PostalCode = '94' + (1000 + i),
                Status = 'Open - Not Contacted'
            );
            records.add(l);
        }

        // AC3: the insert must not throw because of the distribution.
        // No try/catch here: an exception fails the TEST, which is the point.
        System.runAs(reps[0]) {
            insert records;
        }

        String likeTag = '%' + tag + ' bulk%';
        List<Lead> got = [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c
            FROM Lead
            WHERE Name LIKE :likeTag
        ];
        System.assertEquals(bulk, got.size(),
            'AC3: every imported record is still there');
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        Integer min = null;
        Integer max = null;
        for (Lead l : got) {
            System.assertEquals(true, l.OwnerId != null,
                'AC3: every lead got an owner');
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC4: automatic, no hand work');
            System.assertEquals('Region', l.Owner_Distribution__c,
                'AC4: nobody had to be skipped in this fixture');
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
        System.assertEquals(3, perRep.size(),
            'AC3: all three colleagues of the region share the leads');
        for (Id uid : perRep.keySet()) {
            Integer c = perRep.get(uid);
            if (min == null || c < min) { min = c; }
            if (max == null || c > max) { max = c; }
        }
        System.assertEquals(1, max - min,
            'AC4: balanced across all chunks, one lead tolerance');
    }

    // AC4 measure: a size beyond the trigger chunk size (200) proves more than
    // one chunk ran and still stayed balanced.
    @Testable
    @isTest
    static void ac04_multi_chunk_balance() {
        setup(3);
        bulk = 450;
        List<SObject> records = new List<SObject>();
        for (Integer i = 0; i < bulk; i++) {
            records.add(new Lead(
                CompanyName = 'TEST-SCRUM-487 Chunk ' + i,
                Name = tag + ' chunk',
                PostalCode = '94' + (2000 + i),
                Status = 'Open - Not Contacted'
            ));
        }
        System.runAs(reps[0]) {
            insert records;
        }
        String likeTag = '%' + tag + ' chunk%';
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        List<Lead> got = [
            SELECT Id, OwnerId FROM Lead WHERE Name LIKE :likeTag
        ];
        System.assertEquals(450, got.size(),
            'AC4: 450 records means at least three trigger chunks');
        for (Lead l : got) {
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
        System.assertEquals(3, perRep.size(),
            'AC4: the chunks share the region');
        List<Integer> counts = new List<Integer>();
        for (Id uid : perRep.keySet()) {
            counts.add(perRep.get(uid));
        }
        counts.sort();
        System.assertEquals(150, counts[0],
            'AC4: exactly one third each, so the tally crossed the chunks');
    }
}
