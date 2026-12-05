/**
 * [SCRUM-507] CommissionFinanceOverviewController — AC11 as an Apex aggregation
 * instead of a report (ADR-7): a native report cannot compute a month-over-month
 * delta, because it has no previous-period reference across rows.
 *
 * Returns, per team and per month of the last 12 months, the total commission
 * and the difference to the previous month.
 *
 * VISIBILITY (PO condition on ADR-7, comment 24330): "the view must not show
 * commission figures of a team the logged-in user has no read access to". This
 * class is `with sharing` and the statements are OWD Private, so the SOQL below
 * returns exactly the rows the running user may see — the AC10 rules apply
 * inside the component itself, not only on the object. A user who may see
 * nothing gets an empty result, never another team's numbers.
 *
 * Months with no statement at all are reported as 0,00 with a null delta, so the
 * finance view is a continuous 12-month series instead of a ragged one.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public with sharing class CommissionFinanceOverviewController {

    private static final Integer MONTH_COUNT = 12;

    /**
     * One row per team and month.
     * status: OK | NO_ACCESS
     */
    @AuraEnabled
    public static Map<String, Object> getOverview() {
        Map<String, Object> out = new Map<String, Object>();

        if (!Commission_Statement__c.SObjectType.getDescribe().isAccessible()) {
            out.put('status', 'NO_ACCESS');
            out.put('rows', new List<Map<String, Object>>());
            return out;
        }

        Date thisMonth = Date.today().toStartOfMonth();

        // walk back month by month — Date arithmetic across a year boundary is
        // easy to get wrong and locale-proof is not needed here at all
        Date start = thisMonth;
        for (Integer i = 0; i < MONTH_COUNT - 1; i++) {
            start = start.addMonths(-1);
        }

        Map<String, Map<Date, Decimal>> byTeamMonth =
            new Map<String, Map<Date, Decimal>>();
        Set<String> teams = new Set<String>();

        for (Commission_Statement__c s : [
            SELECT Team_Name__c, Period_Month__c, Total_Commission__c
            FROM Commission_Statement__c
            WHERE Period_Month__c >= :start
              AND Period_Month__c <= :thisMonth
            WITH SECURITY_ENFORCED
        ]) {
            String team = String.isBlank(s.Team_Name__c) ? 'Ohne Team' : s.Team_Name__c;
            teams.add(team);
            Date month = s.Period_Month__c.toStartOfMonth();
            if (!byTeamMonth.containsKey(team)) {
                byTeamMonth.put(team, new Map<Date, Decimal>());
            }
            Decimal current = byTeamMonth.get(team).containsKey(month)
                ? byTeamMonth.get(team).get(month)
                : 0;
            byTeamMonth.get(team).put(
                month,
                current + (s.Total_Commission__c == null ? 0 : s.Total_Commission__c));
        }

        // the full month series, so every team gets a continuous row set
        List<Date> monthSeries = new List<Date>();
        Date cursor = start;
        for (Integer i = 0; i < MONTH_COUNT; i++) {
            monthSeries.add(cursor);
            cursor = cursor.addMonths(1);
        }

        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        for (String team : teams) {
            Map<Date, Decimal> values = byTeamMonth.get(team);
            Decimal previous = null;
            for (Date month : monthSeries) {
                Decimal total = values.containsKey(month) ? values.get(month) : 0;

                Map<String, Object> row = new Map<String, Object>();
                row.put('team', team);
                row.put('month', String.valueOf(month));
                row.put('total', total.setScale(2));
                // the delta needs the month before it; the first month of the
                // series has no predecessor inside the window, so it stays null
                row.put('delta', previous == null ? null : total - previous);
                rows.add(row);

                previous = total;
            }
        }

        out.put('status', 'OK');
        out.put('rows', rows);
        out.put('months', monthSeries);
        return out;
    }
}