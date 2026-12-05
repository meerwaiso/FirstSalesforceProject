/**
 * [SCRUM-507] Shared fixtures for the four SCRUM507 test classes.
 * Not a test class itself — no @isTest — so it is covered by the tests that call
 * it rather than counted as untested code.
 *
 * HOUSE RULE (442/467, enforced by CI RunLocalTests): all User and
 * PermissionSetAssignment DML happens strictly FIRST, every later DML goes under
 * one System.runAs. mkUser/mkManager are therefore the only helpers that touch
 * setup objects, and callers must invoke them before any business DML.
 *
 * @author developer-agent
 * @date 2026-12-5
 */
public class SCRUM507CommissionFixtures {

    /** PSs the pre-existing Opportunity triggers (381/449/459) need, because they
     *  write their own fields unguarded. House list, copied from
     *  SCRUM506_DecisionMakerFlsTest foreignPs(). */
    public static List<String> foreignPs() {
        return new List<String>{
            'SCRUM381_LeadFollowUp',
            'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
            'SCRUM449OpportunityRisk'
        };
    }

    public static Id standardProfile() {
        return [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id;
    }

    /**
     * Creates a user and assigns the named Permission Sets.
     * SETUP DML — call before any business DML.
     */
    public static User mkUser(String tag, List<String> psNames) {
        return mkUser(tag, psNames, null);
    }

    public static User mkUser(String tag, List<String> psNames, Id managerId) {
        User u = new User(
            ProfileId = standardProfile(),
            LastName = 'Scr507-' + tag,
            Alias = ('s507' + tag).left(8),
            Email = 'scr507-' + tag + '-' + DateTime.now().getTime() + '@example.invalid',
            Username = 'scr507-' + tag + '-' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin',
            ManagerId = managerId
        );
        insert u;

        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (String psName : psNames) {
            for (PermissionSet ps : [
                SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1
            ]) {
                assignments.add(new PermissionSetAssignment(
                    PermissionSetId = ps.Id, AssigneeId = u.Id));
            }
        }
        if (!assignments.isEmpty()) {
            insert assignments;
        }
        return u;
    }

    /** The Rep PS plus the PSs the pre-existing Opportunity triggers need. */
    public static List<String> repPs() {
        List<String> ps = new List<String>{ 'SCRUM507_CommissionRep' };
        ps.addAll(foreignPs());
        return ps;
    }

    /** A rep user holding the Admin PS — full CRUD on the six commission objects,
     *  which is what the engine needs to write statements and lines. */
    public static User mkEngineUser(String tag) {
        List<String> ps = new List<String>{ 'SCRUM507_CommissionAdmin' };
        ps.addAll(foreignPs());
        return mkUser(tag, ps);
    }

    // ---- business fixtures (all of these are non-setup DML) ----

    public static Rep_Quarterly_Target__c mkTarget(
        Id repId, Integer year, Integer quarter, Decimal amount) {
        Rep_Quarterly_Target__c t = new Rep_Quarterly_Target__c(
            Rep__c = repId,
            Quarter_Year__c = year,
            Quarter_Number__c = quarter,
            Target_Amount__c = amount
        );
        insert t;
        return t;
    }

    public static Commission_Rate__c mkRate(
        Id repId, Integer year, Integer quarter, String family,
        Decimal baseRate, Decimal aboveRate) {
        Commission_Rate__c r = new Commission_Rate__c(
            Rep__c = repId,
            Quarter_Year__c = year,
            Quarter_Number__c = quarter,
            Product_Family__c = family,
            Base_Rate__c = baseRate,
            Above_Target_Rate__c = aboveRate
        );
        insert r;
        return r;
    }

    public static Opportunity mkDeal(
        String name, Decimal amount, Date closeDate, Boolean isWon, String family) {
        Opportunity o = new Opportunity(
            Name = name,
            StageName = isWon ? 'Closed Won' : 'Negotiation/Review',
            Amount = amount,
            CloseDate = closeDate,
            Commission_Product_Family__c = family
        );
        insert o;
        return o;
    }

    public static Deal_Commission_Split__c mkSplit(Id dealId, Id repId, Decimal pct) {
        Deal_Commission_Split__c s = new Deal_Commission_Split__c(
            Opportunity__c = dealId,
            Rep__c = repId,
            Share_Percent__c = pct
        );
        insert s;
        return s;
    }

    /**
     * A deal's splits MUST be inserted in ONE statement: the BEFORE trigger sums
     * the persisted rows plus the rows of the current transaction, so inserting a
     * 60 % row on its own is rejected (60 != 100) and the deal can never be built.
     * This helper is the only correct way to create a multi-rep deal.
     */
    public static List<Deal_Commission_Split__c> mkSplits(
        Id dealId, List<Id> repIds, List<Decimal> percents) {
        List<Deal_Commission_Split__c> rows = new List<Deal_Commission_Split__c>();
        for (Integer i = 0; i < repIds.size(); i++) {
            rows.add(new Deal_Commission_Split__c(
                Opportunity__c = dealId,
                Rep__c = repIds[i],
                Share_Percent__c = percents[i]
            ));
        }
        insert rows;
        return rows;
    }

    public static Commission_Event__c mkEvent(
        Id dealId, Id repId, String type, Decimal previous, Decimal next) {
        Commission_Event__c e = new Commission_Event__c(
            Deal__c = dealId,
            Rep__c = repId,
            Event_Type__c = type,
            Previous_Amount__c = previous,
            New_Amount__c = next
        );
        insert e;
        return e;
    }

    /** Sum of Commission_Amount__c over the lines of one statement. */
    public static Decimal totalOf(Id statementId) {
        Decimal sum = 0;
        for (Commission_Statement_Line__c l : [
            SELECT Commission_Amount__c FROM Commission_Statement_Line__c
            WHERE Statement__c = :statementId
        ]) {
            sum += l.Commission_Amount__c == null ? 0 : l.Commission_Amount__c;
        }
        return sum;
    }

    public static List<Commission_Statement_Line__c> linesOf(Id statementId) {
        return [
            SELECT Id, Deal__c, Deal_Number__c, Line_Type__c, Product_Family__c,
                   Share_Percent__c, Rate__c, Share_Amount__c, Commission_Amount__c
            FROM Commission_Statement_Line__c
            WHERE Statement__c = :statementId
            ORDER BY Close_Date__c ASC, Id ASC
        ];
    }
}