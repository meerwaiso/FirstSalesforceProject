/**
 * [SCRUM-547] FLS-Test der drei neuen Objekte — positives und negatives
 * Zugriffs-Protokoll, Haus-Pattern SCRUM516LeadScoreFlsTest /
 * SCRUM472CompanySizeFlsTest (alle gemessen):
 *   - Negativa NUR über getDescribe().isAccessible()/isUpdateable()-READS
 *     INNERHALB System.runAs, asserted OUTSIDE any try. KEINE
 *     try/catch-SELECT- oder DML-write-Probes: Haus-Lektion 430/470/515 —
 *     sie können nicht zuverlässig fehlschlagen (Apex-DML umgeht
 *     edit=false auf lesbaren Feldern; plain SOQL in runAs erzwingt
 *     keine Feld-FLS). Die UI-Weigerung ist die Playwright-Aufgabe des
 *     Testers.
 *   - PRECONDITION: der Standard-User hat object-level Zugriff auf die
 *     neuen Objekte NUR über die 547-PSen (OWD Private, kein Profil-
 *     Zugriff) — daher ist die Objektebene selbst Teil der Negativa.
 *   - MIXED_DML (Haus-Regel): User- und PSA-Insert (Setup-DML) laufen
 *     zuerst im Systemkontext; es gibt in dieser Klasse KEINE
 *     Non-Setup-DML — reineste Form.
 *
 * Geprüfte Zusagen (gemessen aus den deployten PS-Metadaten):
 *   SCRUM547_Realignment_Read  : alle Felder der drei Objekte
 *                                readable=true, editable=false.
 *   SCRUM547_Realignment_Manager: Plan+Mapping+Move editing (Decision,
 *                                Status, Effective_Date, Target_Owner...).
 *   OHNE PS                    : Objekte/ Felder inaccessible (Negativa).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
@isTest
private class SCRUM547RealignmentFlsTest {

    private static Profile stdUser;

    private static void baseSetup() {
        // SOQL only — no DML here (MIXED_DML house rule).
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    private static User mkUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdUser.Id,
            LastName = 'SCRUM-547 ' + n,
            Alias = ('s547f' + n).left(8),
            Email = 'scr547f_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr547f_' + n + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML — first, system context
        return u;
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' is deployed in Test-Org (phase 3 of the deploy)');
        return found[0].Id;
    }

    private static void assign(String psName, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId, PermissionSetId = lookupPs(psName)); // setup DML
    }

    // ---- F1: Read-PS — Objekte sichtbar, Felder read-only -----------------
    @isTest
    static void readPs_objectVisible_fieldsReadOnly() {
        baseSetup();
        User u = mkUser('read');
        assign('SCRUM547_Realignment_Read', u.Id);

        Boolean planAccessible;
        Boolean moveStatusReadable;
        Boolean moveStatusUpdatable;
        Boolean moveDecisionUpdatable;
        Boolean mappingTargetReadable;
        System.runAs(u) {
            planAccessible =
                SalesRegionRealignment__c.getSObjectType().getDescribe().isAccessible();
            moveStatusReadable =
                Realignment_Move__c.Status__c.getDescribe().isAccessible();
            moveStatusUpdatable =
                Realignment_Move__c.Status__c.getDescribe().isUpdateable();
            moveDecisionUpdatable =
                Realignment_Move__c.Decision__c.getDescribe().isUpdateable();
            mappingTargetReadable =
                Realignment_Mapping__c.Target_Owner__c.getDescribe().isAccessible();
        }
        System.assertEquals(true, planAccessible,
            'F1: Read-PS grants object access to the plan object.');
        System.assertEquals(true, moveStatusReadable,
            'F1: Read-PS makes the move status readable.');
        System.assertEquals(false, moveStatusUpdatable,
            'F1: Read-PS is read-only — status NOT updatable.');
        System.assertEquals(false, moveDecisionUpdatable,
            'F1: Read-PS is read-only — decision NOT updatable.');
        System.assertEquals(true, mappingTargetReadable,
            'F1: mapping target owner readable under Read-PS.');
    }

    // ---- F2: Manager-PS — Planpflege + Entscheidungen editierbar ----------
    @isTest
    static void managerPs_planAndDecisionsUpdatable() {
        baseSetup();
        User u = mkUser('mgr');
        assign('SCRUM547_Realignment_Manager', u.Id);

        Boolean statusUpdatable;
        Boolean dateUpdatable;
        Boolean decisionUpdatable;
        Boolean targetUpdatable;
        Boolean releasedByUpdatable;
        System.runAs(u) {
            statusUpdatable =
                SalesRegionRealignment__c.Status__c.getDescribe().isUpdateable();
            dateUpdatable =
                SalesRegionRealignment__c.Effective_Date__c.getDescribe().isUpdateable();
            decisionUpdatable =
                Realignment_Move__c.Decision__c.getDescribe().isUpdateable();
            targetUpdatable =
                Realignment_Mapping__c.Target_Owner__c.getDescribe().isUpdateable();
            releasedByUpdatable =
                SalesRegionRealignment__c.Released_By__c.getDescribe().isUpdateable();
        }
        System.assertEquals(true, statusUpdatable,
            'F2: the manager sets the release status.');
        System.assertEquals(true, dateUpdatable,
            'F2: the manager sets the effective date.');
        System.assertEquals(true, decisionUpdatable,
            'F2: the manager decides per key-account row.');
        System.assertEquals(true, targetUpdatable,
            'F2: the manager maintains the mapping target.');
        System.assertEquals(true, releasedByUpdatable,
            'F2: the trigger stamps Released_By in USER mode — the manager '
                + 'needs edit-FLS on it (house 459/505).');
    }

    // ---- F3: Negativa — ohne PS sind die Objekte unsicht ------------------
    @isTest
    static void noPs_objectsInaccessible() {
        baseSetup();
        User u = mkUser('none');
        // KEIN 547-PS zugewiesen — Standard User, OWD Private.

        Boolean planAccessible;
        Boolean moveStatusReadable;
        Boolean mappingAccessible;
        System.runAs(u) {
            planAccessible =
                SalesRegionRealignment__c.getSObjectType().getDescribe().isAccessible();
            moveStatusReadable =
                Realignment_Move__c.Status__c.getDescribe().isAccessible();
            mappingAccessible =
                Realignment_Mapping__c.getSObjectType().getDescribe().isAccessible();
        }
        System.assertEquals(false, planAccessible,
            'F3/negative: without the PS the plan object is NOT accessible.');
        System.assertEquals(false, moveStatusReadable,
            'F3/negative: without the PS the move status is NOT readable.');
        System.assertEquals(false, mappingAccessible,
            'F3/negative: without the PS the mapping object is NOT accessible.');
    }
}