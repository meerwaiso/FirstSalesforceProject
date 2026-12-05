/**
 * [SCRUM-507] CommissionConfigKeyHandler — computes the duplicate tokens of
 * Rep_Quarterly_Target__c and Commission_Rate__c.
 *
 * The tokens are plain Text fields with External ID + Unique, because the
 * platform rejects `unique` on formula fields (measured 2026-12-05). They are
 * filled here on before insert/update so that Sales Operations never has to see
 * them, and the database enforces "one target per rep and quarter" and "one rate
 * row per rep, quarter and family" on its own.
 *
 * A blank Rep__c is left alone on purpose: the field cannot be required at
 * metadata level (a required Lookup(User) is not deployable in this org —
 * measured), so the engine and the tests are what guarantee it is set. Writing
 * a key without a rep would produce a token that collides with every other
 * incomplete row.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionConfigKeyHandler {

    public static void fillTargetKeys(List<Rep_Quarterly_Target__c> rows) {
        if (rows == null || rows.isEmpty()) {
            return;
        }
        for (Rep_Quarterly_Target__c r : rows) {
            if (r.Rep__c == null) {
                continue;
            }
            r.Unique_Key__c = r.Rep__c
                + '-' + text(r.Quarter_Year__c)
                + '-Q' + text(r.Quarter_Number__c);
        }
    }

    public static void fillRateKeys(List<Commission_Rate__c> rows) {
        if (rows == null || rows.isEmpty()) {
            return;
        }
        for (Commission_Rate__c r : rows) {
            if (r.Rep__c == null) {
                continue;
            }
            r.Unique_Key__c = r.Rep__c
                + '-' + text(r.Quarter_Year__c)
                + '-Q' + text(r.Quarter_Number__c)
                + '-' + (String.isBlank(r.Product_Family__c)
                          ? CommissionStatementService.STANDARD_FAMILY
                          : r.Product_Family__c.trim());
        }
    }

    /** Number fields arrive as Decimal; 2026 must read as "2026", not "2026.00". */
    private static String text(Decimal value) {
        return value == null ? '' : value.setScale(0, RoundingMode.HALF_UP).toPlainString();
    }
}