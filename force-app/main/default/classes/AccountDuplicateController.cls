/**
 * [SCRUM-497] LWC-callable entry points for the duplicate warning (ADR-6: the controller
 * only wraps CustomerDuplicateService, there is no second rule implementation).
 * Flat return values only (house: CustomerTransferController SCRUM-410).
 * Read-only: nothing here writes a field or creates a record (AC9, ADR-3).
 */
public with sharing class AccountDuplicateController {

    @AuraEnabled
    public static List<Map<String, Object>> forRecord(Id recordId) {
        List<Account> recs = [select Id, Name, BillingCity, Website from Account where Id = :recordId];
        if (recs.size() == 0) {
            return new List<Map<String, Object>>();
        }
        List<Account> cand = CustomerDuplicateService.candidatesFor(recs);
        return flatten(CustomerDuplicateService.pairsFor(recs, cand, true));
    }

    @AuraEnabled
    public static List<Map<String, Object>> overview() {
        return flatten(CustomerDuplicateService.overview());
    }

    // The cleanup AppPage (AC8 / ADR-10): the rows PLUS the bounds that produced them, so the
    // page can print "these rows, cap, fixture families" instead of a bare row count (R6).
    @AuraEnabled
    public static Map<String, Object> cleanupList() {
        Map<String, Object> detail = CustomerDuplicateService.overviewDetailed();
        Map<String, Object> out = new Map<String, Object>();
        for (String key : detail.keySet()) {
            if (key == 'rows') {
                out.put('rows', flatten((List<CustomerDuplicateRow>) detail.get(key)));
            } else {
                out.put(key, detail.get(key));
            }
        }
        return out;
    }

    // Pre-save surface: the record is never inserted here, the check runs on a
    // transient sObject (AC1 literal reading, ADR-2).
    @AuraEnabled
    public static List<Map<String, Object>> precheck(String name, String city, String website) {
        Account candidate = new Account();
        candidate.Name = (name == null) ? '' : name;
        candidate.BillingCity = (city == null) ? '' : city;
        candidate.Website = (website == null) ? '' : website;
        List<Account> recs = new List<Account>();
        recs.add(candidate);
        List<Account> cand = CustomerDuplicateService.candidatesFor(recs);
        return flatten(CustomerDuplicateService.pairsFor(recs, cand, false));
    }

    @AuraEnabled
    public static Integer maxEditDistance() {
        return CustomerDuplicateService.MAX_EDIT_DISTANCE;
    }

    static List<Map<String, Object>> flatten(List<CustomerDuplicateRow> rows) {
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        if (orgUrl.endsWith('/')) {
            orgUrl = orgUrl.substring(0, orgUrl.length() - 1);
        }
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        for (CustomerDuplicateRow row : rows) {
            Map<String, Object> m = new Map<String, Object>();
            m.put('aName', row.aName);
            m.put('aCity', row.aCity);
            m.put('aWeb', row.aWeb);
            m.put('bName', row.bName);
            m.put('bCity', row.bCity);
            m.put('bWeb', row.bWeb);
            m.put('reason', row.reason);
            m.put('link', (row.bId == null) ? '' : (orgUrl + '/' + row.bId));
            m.put('editDistance', CustomerDuplicateService.MAX_EDIT_DISTANCE);
            out.add(m);
        }
        return out;
    }
}
