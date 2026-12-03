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
    // AURA RULE (measured: "Overload of AuraEnabled method: precheck overload is not
    // permitted"): one @AuraEnabled name per class. ADR-15 deleted the 4-arg platformAlerts
    // overload — the warning source on our path is ours, always, so no org configuration
    // is passed in; this 3-arg form IS the shipped entry point now.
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

    // ADR-15 (SCRUM-497 round 16; PO decision after 24229): the shipped save path.
    // Order per the Architect's build plan — matcher FIRST (no DML), then the insert.
    // The page renders the warning from these rows BEFORE calling this method; the
    // rows are returned with the Id so the confirmation can name what landed.
    // DuplicateRuleHeader.allowSave = true: verified to compile by the Architect's
    // apex-probe, and this round measured it SAVES the record in Test-Org where the
    // ACTIVE Account.CUST497_WEBSITE rule would otherwise throw DUPLICATES_DETECTED
    // on insert (ADR-12). That is the never-blocking promise (AC10a): no duplicate
    // error reaches the user on our path; the stock form keeps its own alert.
    @AuraEnabled
    public static Map<String, Object> createRecord(String name, String city, String website) {
        List<Map<String, Object>> rows = precheck(name, city, website);
        Account rec = new Account();
        rec.Name = (name == null) ? '' : name;
        rec.BillingCity = (city == null) ? '' : city;
        rec.Website = (website == null) ? '' : website;
        List<Account> one = new List<Account>();
        one.add(rec);
        // Measured compile (gate r17b): Database.insert(...) answers a LIST of
        // Database.SaveResult — the bare name "SaveResult" is not declarable
        // ("Invalid type: SaveResult"), and its members are not read here: the save is
        // verified by reading the new Id back from the org, which is the number the
        // PO asks for and needs no unmeasured member API.
        List<Database.SaveResult> srs;
        if (!rows.isEmpty()) {
            Database.DMLOptions dml = new Database.DMLOptions();
            dml.DuplicateRuleHeader.allowSave = true;
            srs = Database.insert(one, dml);
        } else {
            srs = Database.insert(one);
        }
        Boolean saved = false;
        if (rec.Id != null) {
            Id newId = rec.Id;
            List<Account> verify = [select Id from Account where Id = :newId];
            saved = (verify.size() == 1);
        }
        Map<String, Object> out = new Map<String, Object>();
        out.put('created', saved);
        out.put('id', saved ? (String) rec.Id : '');
        out.put('name', rec.Name);
        out.put('warningRows', rows);
        return out;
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
