/**
 * SCRUM-587 Customer returns: return-specific deadline math.
 *
 * ADR-3: working days = Mon-Fr minus Feiertag__c. The holiday set and the
 * weekday epoch logic live in RecallDeadlineService (SCRUM-564, in Prod
 * since 27.12.2026) — used directly, no third copy (ADR-3). This class
 * only encapsulates the return-specific window (5 working days after
 * arrival) and delegates.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public with sharing class DeviceReturnDeadlineService {

    public static final Integer WINDOW_WORKING_DAYS = 5;

    /**
     * Deadline timestamp: 5 working days after the arrival date, end of
     * day (23:59). Delegates to RecallDeadlineService.deadlineFrom.
     */
    public static DateTime deadlineFromArrival(Date arrivalDate) {
        if (arrivalDate == null) {
            return null;
        }
        DateTime anchor = DateTime.newInstance(arrivalDate, Time.newInstance(0, 0, 0, 0));
        return RecallDeadlineService.deadlineFrom(anchor, WINDOW_WORKING_DAYS);
    }
}