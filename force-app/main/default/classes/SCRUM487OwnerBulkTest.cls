/**
 * [SCRUM-487] AC3/AC4 · an import of several thousand leads must not fail and
 * must stay balanced (bulkCount).
 *
 * WHY 2000 REAL RECORDS: M15 — no test may fake a bulkCount insert (no loop of
 * single inserts, no hand-fed chunk). One insert statement of N records is what
 * a data import is: the trigger fires per chunk of 200 and the per-record cost
 * decides whether the import survives.
 *
 * The fixture count is injectable so the Tester can push it beyond the bulkCount
 * threshold without editing the class.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
@isTest
public class SCRUM487OwnerBulkTest {
    private static Integer bulkCount = 2000;
    private static String tag = null;
    private static List<User> reps = null;
    private static User fallbackUser = null;

    private static User mkTestUser(String n) {
        String clean = n.replaceAll('[^A-Za-z0-9]', '');
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'SCRUM-487 ' + n,
            Alias = ('s487' + n).left(8),
            Email = 'scr487_' + clean + '_' + stamp + '@example.invalid',
            Username = 'scr487_' + clean + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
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
        return found[0].Id;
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


        // House ordering (measured, SCRUM-483): User + PermissionSetAssignment are
        // setup DML; the CMOM config rows are not. Non-setup DML therefore runs
        // inside a System.runAs savepoint, never after the grants in System context.
        System.runAs(reps[0]) {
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
    }

        @isTest
    static void ac03_bulk_import_never_fails() {
        setup(3);
        List<SObject> records = new List<SObject>();
        for (Integer i = 0; i < bulkCount; i++) {
            Lead l = new Lead(
                Company = tag + ' Bulk ' + i,
                LastName = 'TEST-SCRUM-487',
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

        String likeTag = '%' + tag + ' Bulk%';
        List<Lead> got = [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c
            FROM Lead
            WHERE Company LIKE :likeTag
        ];
        System.assertEquals(bulkCount, got.size(),
            'AC3: every imported record is still there');
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        Integer min = null;
        Integer max = null;
        for (Lead l : got) {
            System.assertEquals('Region', l.Owner_Distribution__c,
                'AC4: provenance of an untouched region lead (diagnostic: shows the actual reason)');
            System.assertEquals(true, l.OwnerId != null,
                'AC3: every lead got an owner');
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC4: automatic, no hand work');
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
        @isTest
    static void ac04_multi_chunk_balance() {
        setup(3);
        bulkCount = 450;
        List<SObject> records = new List<SObject>();
        for (Integer i = 0; i < bulkCount; i++) {
            records.add(new Lead(
                Company = tag + ' Chunk ' + i,
                LastName = 'TEST-SCRUM-487',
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
            SELECT Id, OwnerId FROM Lead WHERE Company LIKE :likeTag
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
