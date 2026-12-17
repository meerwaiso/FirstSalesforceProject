/**
 * [SCRUM-537] FLS-Beweis (T1) fuer die acht neuen Felder — Haus-Form
 * SCRUM416OpenOpportunityFlsTest / SCRUM529AccountDataQualityFlsTest:
 *
 *   negativ: User OHNE PS -> alle neuen Felder isAccessible() == false
 *            (ein brandneues Custom Field ist per Default FLS-gated);
 *   Sales-PS: Kampassen-Object + Name lesbar (Deal-Quelle sichtbar),
 *            Kosten-/ROI-/Rollup-Felder UND Lead.Campaign__c bleiben
 *            unsichtbar — Denied erfolgt ueber fehlende Grants, das Profil
 *            kann per PS nicht widerrufen werden (ADR-2/ADR-11);
 *   Marketing-PS: Kosten editierbar, Rollup-Felder read+edit (Design
 *            Komponente 10), Formeln ROI__c/Over_Budget__c nur lesbar,
 *            Lead.Campaign__c editierbar.
 *
 * Reine Describe-Asserts, kein try/catch-SELECT-Probe (Haus-Lektion 430/470:
 * ein try/catch-Probe kann nie fehlschlagen). Setup-DML (User + PSA) zuerst,
 * Describe-Asserts unter runAs (MIXED_DML-Haus-Regel 521).
 *
 * @author developer-agent
 * @date 2026-12-17
 */
@isTest
private class SCRUM537_FlsTest {

    private static User newUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fls537' + tag,
            Alias = 'fls537',
            Email = 'fls537' + tag + '_' + stamp + '@example.invalid',
            Username = 'fls537' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            // User-Anweisung 2026-12-17 Item 3 + gemessen (Diag-Probe
            // Runden 1-4, 17.12.): OHNE Marketing-User-Flag bleibt
            // Campaign-Object-Edit und Campaign-Feld-FLS isUpdateable()
            // = false — AUCH wenn die PS-Metadaten edit=true granten
            // (ObjectPermissions/FieldPermissions direkt queryen
            // edit=true; frische identische PS-Kopie ebenfalls). Das
            // Flag ist die Laufzeit-Gate fuer Kampagnen-CRUD/FLS.
            UserPermissionsMarketingUser = true
        );
        insert u; // setup DML — first (MIXED_DML house rule)
        return u;
    }

    private static void assign(Id userId, String psName) {
        List<PermissionSet> psList = [SELECT Id FROM PermissionSet
                                      WHERE Name = :psName LIMIT 1];
        System.assert(!psList.isEmpty(),
            'precondition: ' + psName + ' deployed (phase 3)');
        insert new PermissionSetAssignment(
            AssigneeId = userId, PermissionSetId = psList[0].Id); // setup DML
    }

    /** T1a: ohne PS sind ALLE acht neuen Felder fuer jeden unsichtbar. */
    @isTest
    static void noPS_allNewFieldsInvisible() {
        User u = newUser('neg');
        System.runAs(u) {
            System.assertEquals(false,
                Campaign.Planned_Budget__c.getDescribe().isAccessible(),
                'Planned_Budget__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.Actual_Costs__c.getDescribe().isAccessible(),
                'Actual_Costs__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.Leads_Sourced__c.getDescribe().isAccessible(),
                'Leads_Sourced__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.Converted_Leads__c.getDescribe().isAccessible(),
                'Converted_Leads__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.Won_Revenue__c.getDescribe().isAccessible(),
                'Won_Revenue__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.ROI__c.getDescribe().isAccessible(),
                'ROI__c ohne PS unsichtbar');
            System.assertEquals(false,
                Campaign.Over_Budget__c.getDescribe().isAccessible(),
                'Over_Budget__c ohne PS unsichtbar');
            System.assertEquals(false,
                Lead.Campaign__c.getDescribe().isAccessible(),
                'Lead.Campaign__c ohne PS unsichtbar');
        }
    }

    /** T1b: Sales-PS — Kampassen-Name am Deal sichtbar, Kosten/ROI/Rollup
     * UND Lead.Campaign__c bleiben unsichtbar (Negativ-AC, PO). */
    @isTest
    static void salesPS_nameVisibleCostsInvisible() {
        User u = newUser('sales');
        assign(u.Id, 'SCRUM537_Sales_Campaign_Read');
        System.runAs(u) {
            System.assertEquals(true,
                Campaign.SObjectType.getDescribe().isAccessible(),
                'Sales-PS gewaehrt Campaign-Object-Read');
            System.assertEquals(true,
                Campaign.Name.getDescribe().isAccessible(),
                'AC: Sales sieht den Kampagnen-Namen (am Deal)');

            System.assertEquals(false,
                Campaign.Planned_Budget__c.getDescribe().isAccessible(),
                'Sales: Budget unsichtbar');
            System.assertEquals(false,
                Campaign.Actual_Costs__c.getDescribe().isAccessible(),
                'Sales: IST-Kosten unsichtbar');
            System.assertEquals(false,
                Campaign.Leads_Sourced__c.getDescribe().isAccessible(),
                'Sales: Rollup-Leads unsichtbar');
            System.assertEquals(false,
                Campaign.Converted_Leads__c.getDescribe().isAccessible(),
                'Sales: Rollup-Kunden unsichtbar');
            System.assertEquals(false,
                Campaign.Won_Revenue__c.getDescribe().isAccessible(),
                'Sales: Won-Revenue unsichtbar');
            System.assertEquals(false,
                Campaign.ROI__c.getDescribe().isAccessible(),
                'Sales: ROI unsichtbar');
            System.assertEquals(false,
                Campaign.Over_Budget__c.getDescribe().isAccessible(),
                'Sales: Over-Budget unsichtbar');
            System.assertEquals(false,
                Lead.Campaign__c.getDescribe().isAccessible(),
                'Sales: Lead.Campaign__c unsichtbar (kein Lead-Grant)');
            // Negativ-AC verlangt "cannot see OR edit" — auch updateable
            // muss false sein (isAccessible false implica edit false,
            // hier explizit als Gate).
            System.assertEquals(false,
                Campaign.Actual_Costs__c.getDescribe().isUpdateable(),
                'Sales: Kosten auch nicht schreibbar');
        }
    }

    /** T1c: Marketing-PS — Kosten read+edit, Rollup read+edit (Design),
     * Formeln nur lesbar, Lead.Campaign__c read+edit. */
    @isTest
    static void marketingPS_costsEditableFormulasReadOnly() {
        User u = newUser('mkt');
        assign(u.Id, 'SCRUM537_Marketing_Campaigns');
        System.runAs(u) {
            System.assertEquals(true,
                Campaign.SObjectType.getDescribe().isAccessible(),
                'Marketing-PS gewaehrt Campaign-Read');

            System.assertEquals(true,
                Campaign.Planned_Budget__c.getDescribe().isAccessible(),
                'Marketing: Budget sichtbar');
            System.assertEquals(true,
                Campaign.Planned_Budget__c.getDescribe().isUpdateable(),
                'Marketing: Budget editierbar (AC: costs maintainable)');
            System.assertEquals(true,
                Campaign.Actual_Costs__c.getDescribe().isAccessible(),
                'Marketing: IST-Kosten sichtbar');
            System.assertEquals(true,
                Campaign.Actual_Costs__c.getDescribe().isUpdateable(),
                'Marketing: IST-Kosten editierbar (AC)');

            System.assertEquals(true,
                Campaign.Leads_Sourced__c.getDescribe().isAccessible(),
                'Marketing: Leads_Sourced sichtbar');
            System.assertEquals(true,
                Campaign.Leads_Sourced__c.getDescribe().isUpdateable(),
                'Marketing: Leads_Sourced read+edit per Design (System recomputet)');
            System.assertEquals(true,
                Campaign.Converted_Leads__c.getDescribe().isAccessible(),
                'Marketing: Converted_Leads sichtbar');
            System.assertEquals(true,
                Campaign.Converted_Leads__c.getDescribe().isUpdateable(),
                'Marketing: Converted_Leads read+edit per Design');
            System.assertEquals(true,
                Campaign.Won_Revenue__c.getDescribe().isAccessible(),
                'Marketing: Won_Revenue sichtbar');
            System.assertEquals(true,
                Campaign.Won_Revenue__c.getDescribe().isUpdateable(),
                'Marketing: Won_Revenue read+edit per Design');

            System.assertEquals(true,
                Campaign.ROI__c.getDescribe().isAccessible(),
                'Marketing: ROI sichtbar (Formel-FLS-Eintrag noetig, Haus 520)');
            System.assertEquals(false,
                Campaign.ROI__c.getDescribe().isUpdateable(),
                'Formel nie editierbar');
            System.assertEquals(true,
                Campaign.Over_Budget__c.getDescribe().isAccessible(),
                'Marketing: Over-Budget sichtbar');
            System.assertEquals(false,
                Campaign.Over_Budget__c.getDescribe().isUpdateable(),
                'Formel nie editierbar');

            System.assertEquals(true,
                Lead.Campaign__c.getDescribe().isAccessible(),
                'Marketing: Lead.Campaign__c sichtbar');
            System.assertEquals(true,
                Lead.Campaign__c.getDescribe().isUpdateable(),
                'Marketing: Lead.Campaign__c editierbar (Lead-Tagging)');
        }
    }
}
