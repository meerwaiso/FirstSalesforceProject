/**
 * [SCRUM-515] Functional test for the optional picklist
 * Contact.Preferred_Contact_Language__c ("Bevorzugte Kontaktsprache", 4 Werte).
 *
 * Covers:
 *   AC1  optional: a Contact saved WITHOUT the field keeps it null (leer = unbekannt)
 *   AC1  value matrix: Deutsch / English / Français / Italiano persist round-trip
 *   AC1  schema: exactly the four Picklist values exist, restricted=true
 *   AC1  an invalid value is rejected (restricted Picklist)
 *   AC4  a Contact saved without the field stays empty — combined with the org-level
 *        count(non-null)=0 measured right after deploy, this is "Bestandskontakte leer"
 *   AC1  clearing back to empty saves (required=false, no ValidationRule, ADR-1)
 *
 * FLS-Gate / CI-Lücke C (house form SCRUM470PreferredContactMethodTest, SCRUM442):
 *   JEDE fachliche DML/SELECT on the NEW field runs under System.runAs(user); the User and
 *   its PermissionSetAssignment are inserted STRICTLY FIRST (a User cannot grant himself a
 *   PSA; mixed order reddens MIXED_DML_OPERATION in CI RunLocalTests).
 *
 * House shape 1:1 from SCRUM470PreferredContactMethodTest (same object, same field kind,
 * same Read+Edit PS) — verified green in this org.
 */
@isTest
private class SCRUM515PreferredContactLanguageTest {

    private static final String PS_NAME = 'SCRUM515_PreferredContactLanguage';

    /** Frischer Standard-User (Hausform SCRUM430/424/470; de_DE + UTC rejected in this org). */
    private static User mkTestUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String sfx = String.valueOf(System.now().getTime());
        User u = new User(
            ProfileId            = p.Id,
            LastName             = 'Lang515',
            Alias                = 'l515' + tag,
            Email                = 'l515' + tag + sfx + '@x.invalid',
            Username             = 'l515' + tag + sfx + '@x.invalid',
            EmailEncodingKey     = 'UTF-8',
            LanguageLocaleKey    = 'en_US',
            LocaleSidKey         = 'en_US',
            TimeZoneSidKey       = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    /** PS-Zuweisung als Setup ZUERST, then the fachliche DML inside runAs (Lücke C). */
    private static void assignPS(User u) {
        Id psId = [SELECT Id FROM PermissionSet WHERE Name = :PS_NAME LIMIT 1].Id;
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psId);
    }

    // ---- AC1/AC4: leer bleibt leer (unbekannt, kein Backfill) ---------------
    @isTest
    static void empty_stays_empty() {
        User u = mkTestUser('em');
        assignPS(u);
        String v;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-EMPTY');
            insert c;
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :c.Id LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals(null, v, 'AC1/AC4: a Contact saved without a language keeps the field null.');
    }

    // ---- AC1: value matrix ---------------------------------------------------
    @isTest
    static void value_deutsch() {
        User u = mkTestUser('de');
        assignPS(u);
        String v;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-DE', Preferred_Contact_Language__c = 'Deutsch');
            insert c;
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :c.Id LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Deutsch', v, 'AC1: Deutsch persistiert.');
    }

    @isTest
    static void value_english() {
        User u = mkTestUser('en');
        assignPS(u);
        String v;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-EN', Preferred_Contact_Language__c = 'English');
            insert c;
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :c.Id LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('English', v, 'AC1: English persistiert.');
    }

    @isTest
    static void value_francais() {
        User u = mkTestUser('fr');
        assignPS(u);
        String v;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-FR', Preferred_Contact_Language__c = 'Français');
            insert c;
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :c.Id LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Français', v, 'AC1: Français (Unicode) persistiert.');
    }

    @isTest
    static void value_italiano() {
        User u = mkTestUser('it');
        assignPS(u);
        String v;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-IT', Preferred_Contact_Language__c = 'Italiano');
            insert c;
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :c.Id LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Italiano', v, 'AC1: Italiano persistiert.');
    }

    // ---- AC1: set + change, old value gone -----------------------------------
    @isTest
    static void overwrite_deutsch_to_english() {
        User u = mkTestUser('ow');
        assignPS(u);
        Id cid;
        String v1;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-OW', Preferred_Contact_Language__c = 'Deutsch');
            insert c;
            cid = c.Id;
            v1 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :cid LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Deutsch', v1, 'Precondition: Deutsch stored.');

        String v2;
        System.runAs(u) {
            Contact c2 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :cid LIMIT 1];
            c2.Preferred_Contact_Language__c = 'English';
            update c2;
            v2 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :cid LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('English', v2, 'AC1: value changed, the old Deutsch value is gone.');
    }

    // ---- AC1: clearing back to empty ------------------------------------------
    @isTest
    static void clear_back_to_empty() {
        User u = mkTestUser('cl');
        assignPS(u);
        Id cid;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-CL', Preferred_Contact_Language__c = 'Italiano');
            insert c;
            cid = c.Id;
        }
        System.runAs(u) {
            Contact c2 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :cid LIMIT 1];
            c2.Preferred_Contact_Language__c = null;
            update c2; // no exception = clearing is allowed (AC1: leerer Wert möglich)
        }
        String v;
        System.runAs(u) {
            v = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :cid LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals(null, v, 'AC1: clearing the language back to empty saves.');
    }

    // ---- AC1: exactly the 4 Picklist values, restricted ------------------------
    @isTest
    static void schema_exactly_four_values_restricted() {
        Set<String> values = new Set<String>();
        for (Schema.PicklistEntry e : Contact.Preferred_Contact_Language__c.getDescribe().getPicklistValues()) {
            values.add(e.getValue());
        }
        Set<String> expected = new Set<String>{ 'Deutsch', 'English', 'Français', 'Italiano' };
        System.assertEquals(4, values.size(), 'AC1: exactly 4 Picklist values.');
        System.assertEquals(expected, values, 'AC1: the values are exactly Deutsch / English / Français / Italiano.');
        System.assertEquals(true, Contact.Preferred_Contact_Language__c.getDescribe().getRestricted(),
            'AC1/ADR-2: the Picklist is restricted — only the four PO values are valid.');
    }

    // ---- AC1: an invalid value is rejected -------------------------------------
    @isTest
    static void invalid_value_rejected() {
        User u = mkTestUser('iv');
        assignPS(u);
        Boolean threw = false;
        System.runAs(u) {
            try {
                Contact c = new Contact(LastName = 'TEST-SCRUM-515-IV', Preferred_Contact_Language__c = 'Spanish');
                insert c;
            } catch (Exception e) {
                threw = true; // INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST — the wall of the restricted picklist.
            }
        }
        System.assert(threw,
            'AC1: a value outside the four PO entries must be rejected (restricted Picklist, ADR-2).');
    }
}
