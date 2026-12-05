/**
 * [SCRUM-507] AC10 / T7 — visibility and FLS.
 *
 * TWO ORTHOGONAL QUESTIONS, and this class keeps them apart on purpose:
 *
 *  - RECORD visibility (who may see a row)  → OWD Private + share rows (ADR-3)
 *  - FIELD visibility (which columns exist) → FLS, never inherited from CRUD
 *
 * The record tests below answer the first, the describe tests the second. Keeping
 * them separate matters because a record test can pass for the WRONG reason: a
 * user who cannot see a statement because of sharing tells you nothing about
 * whether the Permission Set grants the field.
 *
 * WHY THE ENGINE RUNS AS A SEPARATE ADMIN USER: CommissionStatementService is
 * `without sharing`, which bypasses record-level sharing but NOT object CRUD or
 * FLS. Running the engine as a read-only rep would therefore fail on the very
 * first DML statement. So one Admin-PS user writes everything — including
 * OwnerId = the rep, which is what makes the ownership tests meaningful — while
 * the role users only ever READ or are denied.
 *
 * HOUSE RULE (442/467): User / PermissionSetAssignment DML strictly first, all
 * business DML afterwards under System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
private class SCRUM507CommissionFlsTest {

    private static final Date MONTH = Date.newInstance(2026, 2, 1);

    private class Actors {
        User engine;
        User owner;
        User colleague;
        User manager;
        User finance;
        User salesOps;
        User outsider;
    }

    /** SETUP DML — runs strictly before any business DML. */
    private static Actors mkActors(String tag) {
        Actors a = new Actors();
        a.engine = SCRUM507CommissionFixtures.mkEngineUser(tag + 'e');
        a.manager = SCRUM507CommissionFixtures.mkUser(
            tag + 'm', new List<String>{ 'SCRUM507_CommissionManager' });
        a.owner = SCRUM507CommissionFixtures.mkUser(
            tag + 'o', SCRUM507CommissionFixtures.repPs(), a.manager.Id);
        a.colleague = SCRUM507CommissionFixtures.mkUser(
            tag + 'c', SCRUM507CommissionFixtures.repPs());
        a.finance = SCRUM507CommissionFixtures.mkUser(
            tag + 'f', new List<String>{ 'SCRUM507_CommissionFinance' });
        a.salesOps = SCRUM507CommissionFixtures.mkUser(
            tag + 's', new List<String>{ 'SCRUM507_CommissionSalesOps' });
        // no commission Permission Set at all — the control case
        a.outsider = SCRUM507CommissionFixtures.mkUser(
            tag + 'x', SCRUM507CommissionFixtures.foreignPs());
        return a;
    }

    /** Gives `rep` a won deal and writes its February statement. Runs as engine. */
    private static Id mkStatement(User engine, User rep) {
        SCRUM507CommissionFixtures.mkTarget(rep.Id, 2026, 1, 100000.00);
        SCRUM507CommissionFixtures.mkRate(rep.Id, 2026, 1,
                                          CommissionStatementService.STANDARD_FAMILY,
                                          5.00, 8.00);
        Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
            'SCRUM-507 FLS deal', 10000.00, Date.newInstance(2026, 2, 10), true, null);
        SCRUM507CommissionFixtures.mkSplit(deal.Id, rep.Id, 100.00);
        List<Commission_Statement__c> written =
            CommissionStatementService.calculate(new Set<Id>{ rep.Id }, MONTH);
        System.assertEquals(1, written.size(), 'Fixture: eine Abrechnung erzeugt');
        return written[0].Id;
    }

    // ------------------------------------------------------------------ //
    //  Record visibility                                                  //
    // ------------------------------------------------------------------ //

    /**
     * T7 / AC10 — a rep reads its OWN statement. The engine set OwnerId = rep,
     * so this is ownership access, not a share row.
     */
    @isTest
    static void t7_repSeesOwnStatement() {
        Actors a = mkActors('fl1');

        Test.startTest();
        Id statementId;
        System.runAs(a.engine) {
            statementId = mkStatement(a.engine, a.owner);
        }
        System.runAs(a.owner) {
            List<Commission_Statement__c> mine = [
                SELECT Id, Rep__c, Period_Month__c, Total_Commission__c
                FROM Commission_Statement__c WHERE Id = :statementId
            ];
            System.assertEquals(1, mine.size(), 'Der Rep liest die eigene Abrechnung');
            System.assertEquals(a.owner.Id, mine[0].Rep__c, 'Rep ist zugeordnet');
            System.assertEquals(MONTH, mine[0].Period_Month__c,
                'Period_Month__c ist für den Rep sichtbar (FLS-Lücke vorher geschlossen)');
        }
        Test.stopTest();
    }

    /**
     * T7 / AC10 — a colleague's rep CANNOT read a foreign statement. OWD is
     * Private and no share row exists for the colleague.
     */
    @isTest
    static void t7_repCannotSeeForeignStatement() {
        Actors a = mkActors('fl2');

        Test.startTest();
        Id foreignId;
        System.runAs(a.engine) {
            foreignId = mkStatement(a.engine, a.owner);
        }
        System.runAs(a.colleague) {
            List<Commission_Statement__c> visible = [
                SELECT Id FROM Commission_Statement__c WHERE Id = :foreignId
            ];
            System.assertEquals(0, visible.size(),
                'AC10: ein fremder Rep sieht die Abrechnung nicht (OWD Private)');
        }
        Test.stopTest();
    }

    /**
     * AC10 / ADR-3 — the manager sees the team's statements through the share rows
     * the engine injects, WITHOUT View All.
     */
    @isTest
    static void ac10_managerSeesTeamStatementViaShare() {
        Actors a = mkActors('fl3');

        Test.startTest();
        Id statementId;
        System.runAs(a.engine) {
            statementId = mkStatement(a.engine, a.owner);
        }
        System.runAs(a.manager) {
            List<Commission_Statement__c> visible = [
                SELECT Id FROM Commission_Statement__c WHERE Id = :statementId
            ];
            System.assertEquals(1, visible.size(),
                'ADR-3: der Manager sieht die Abrechnung über die Share-Zeile');

            List<Commission_Statement_Line__c> lines = [
                SELECT Id FROM Commission_Statement_Line__c WHERE Statement__c = :statementId
            ];
            System.assert(!lines.isEmpty(), 'und auch die Zeilen sind erreichbar');
        }
        Test.stopTest();
    }

    /**
     * AC10 — Finance sees EVERY statement (View All), including one it does not
     * own and has no share row for.
     */
    @isTest
    static void ac10_financeSeesAllStatements() {
        Actors a = mkActors('fl4');

        Test.startTest();
        Id statementId;
        System.runAs(a.engine) {
            statementId = mkStatement(a.engine, a.owner);
        }
        System.runAs(a.finance) {
            List<Commission_Statement__c> visible = [
                SELECT Id, Total_Commission__c FROM Commission_Statement__c
                WHERE Id = :statementId
            ];
            System.assertEquals(1, visible.size(),
                'AC10: Finance sieht alle Abrechnungen (View All)');
        }
        Test.stopTest();
    }

    // ------------------------------------------------------------------ //
    //  Field-level security — independent of sharing                      //
    // ------------------------------------------------------------------ //

    /**
     * AC10 — the describe checks. These are sharing-independent: they ask whether
     * the FIELD is accessible at all for a given user, so a passing test proves
     * the Permission Set works rather than merely that sharing hid the row.
     */
    @isTest
    static void ac10_fieldLevelSecurityPerRole() {
        Actors a = mkActors('fl5');

        Test.startTest();
        // Rep: reads the statement fields, but may not change any of them
        System.runAs(a.owner) {
            System.assert(
                SObjectType.Commission_Statement__c.Fields.Total_Commission__c
                    .isAccessibleFor(a.owner),
                'Rep darf die Provisions-Spalte lesen');
            System.assert(
                !SObjectType.Commission_Statement__c.Fields.Team_Name__c
                    .isUpdateableFor(a.owner),
                'Rep darf an einer Abrechnung nichts ändern');
        }

        // Sales Ops: maintains the configuration, but no statement field is writable
        System.runAs(a.salesOps) {
            System.assert(
                SObjectType.Rep_Quarterly_Target__c.Fields.Target_Amount__c
                    .isUpdateableFor(a.salesOps),
                'Sales Ops pflegt die Quartalsziele — editierbare FLS nötig');
            System.assert(
                SObjectType.Commission_Rate__c.Fields.Base_Rate__c
                    .isUpdateableFor(a.salesOps),
                'Sales Ops pflegt die Sätze — editierbare FLS nötig');
            System.assert(
                !SObjectType.Commission_Statement__c.Fields.Team_Name__c
                    .isUpdateableFor(a.salesOps),
                'Sales Ops darf keine Abrechnung ändern');
        }

        // A user without any commission PS sees none of the custom fields
        System.runAs(a.outsider) {
            System.assert(
                !SObjectType.Commission_Statement__c.Fields.Total_Commission__c
                    .isAccessibleFor(a.outsider),
                'AC10: ohne Permission Set ist die Spalte unsichtbar — FLS wird nie '
                + 'von Object-CRUD geerbt');
            System.assert(
                !SObjectType.Rep_Quarterly_Target__c.Fields.Target_Amount__c
                    .isAccessibleFor(a.outsider),
                'und auch die Konfigurationsfelder sind unsichtbar');
        }
        Test.stopTest();
    }

    /**
     * AC10 — Sales Ops may not write a statement. The attempt is expected to fail;
     * note that BOTH FLS and sharing contribute here, so the precise FLS claim is
     * made by ac10_fieldLevelSecurityPerRole above and this test only proves the
     * end-to-end outcome a user would hit.
     */
    @isTest
    static void ac10_salesOpsCannotWriteAStatement() {
        Actors a = mkActors('fl6');

        Test.startTest();
        Id statementId;
        System.runAs(a.engine) {
            statementId = mkStatement(a.engine, a.owner);
        }
        System.runAs(a.salesOps) {
            Commission_Statement__c attempt = new Commission_Statement__c(
                Id = statementId, Team_Name__c = 'Von Sales Ops geaendert');
            Boolean threw = false;
            try {
                update attempt;
            } catch (DmlException e) {
                threw = true;
            }
            System.assert(threw, 'AC10: Sales Ops darf eine Abrechnung nicht ändern');
        }
        Test.stopTest();
    }
}