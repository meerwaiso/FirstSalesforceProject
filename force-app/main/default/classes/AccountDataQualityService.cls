/**
 * [SCRUM-529] The ONE definition of the account data quality score
 * (design §4: "single definition, no drift").
 *
 *   score(account) = round(100 * SUM(weights of present elements)
 *                              / SUM(all weights))
 *
 * Elements (design/AC): Industry, Website, Phone, complete billing address
 * (Street+City+PostalCode+Country), at least one Contact with an Email.
 * Weights come from the single-record Data_Quality_Config__c; without a
 * config record the service falls back to the defaults (20 per element), so
 * the backfill runs before any configuration exists.
 *
 * Bulkified by construction (house 516/487): the config is read once per
 * transaction (loadOnce cache), the contact condition is ONE aggregate query
 * per 200-id chunk, the write is ONE bulkified update. No SOQL/DML per record.
 *
 * WRITE MECHANICS (house, measured):
 * - Apex DML bypasses FLS (SCRUM-436): the score fields stay edit=false in
 *   the Read PS (AC: "nur das System schreibt") and the system can write them.
 * - Fresh sObjects carrying Id + the written fields only (house SCRUM-459).
 * - Savepoint-wrapped (house SCRUM-476): an unrelated validation rule or lock
 *   must not kill the account/contact save — the score is simply not written
 *   and the Rebuilder repairs the state.
 * - DML only when score or gaps actually change (update-storm damping).
 *
 * FLS resilience (house 449/487/505): the config is read under the FLS of the
 * ACTING user. loadOnce() never throws — on failure it sets loadFailed and
 * computeForAccounts writes NOTHING; the save survives, the Rebuilder repairs.
 *
 * @author developer-agent
 * @date 2026-12-14
 */
public without sharing class AccountDataQualityService {

    public static final Integer MAX_SCORE = 100;
    public static final Integer MIN_SCORE = 0;
    public static final Integer DEFAULT_WEIGHT = 20;

    // ---- per-transaction cache of the five weights (house 487/516 loadOnce) --
    public static Boolean loaded = false;
    public static Boolean loadFailed = false;
    // SCRUM-529 diagnostics (Prod validation runs 49295175376/49302287413):
    // the AC3 catches keep every save alive — and swallowed the REAL error,
    // so each score silently stayed 0/null in Prod while Test-Org was green
    // (SCRUM516LeadScoreTest, same shape, passed the SAME Prod validation —
    // it is not the Read-PS/editable=false design). Counters + last error
    // make the write path visible to tests: the drift-gate log can then
    // NAME the Prod cause instead of hiding it behind a bare assert.
    public static Integer computeInvocations = 0;
    public static Integer writeAttempts = 0;
    public static Integer writeFailures = 0;
    public static String  lastWriteFailure;
    public static Integer wBranche;
    public static Integer wWebsite;
    public static Integer wTelefon;
    public static Integer wAdresse;
    public static Integer wKontakt;

    /** German labels of the five elements — the gaps list vocabulary. */
    public static final String L_BRANCHE  = 'Branche';
    public static final String L_WEBSITE  = 'Website';
    public static final String L_TELEFON  = 'Telefon';
    public static final String L_ADRESSE  = 'Rechnungsadresse';
    public static final String L_KONTAKT  = 'Kontakt';

    private AccountDataQualityService() {}

    /** Load the weights once per transaction; never per record. Never throws. */
    public static void loadOnce() {
        if (loaded) {
            return;
        }
        loaded = true;
        wBranche = DEFAULT_WEIGHT;
        wWebsite = DEFAULT_WEIGHT;
        wTelefon = DEFAULT_WEIGHT;
        wAdresse = DEFAULT_WEIGHT;
        wKontakt = DEFAULT_WEIGHT;
        try {
            if (configFieldsInvisible()) {
                // House ADR-8: an unreadable config is a visible state, not a
                // crash — the handler writes no score and the save survives.
                loadFailed = true;
                return;
            }
            for (Data_Quality_Config__c row :
                    [SELECT Punkte_Branche__c, Punkte_Website__c,
                            Punkte_Telefon__c, Punkte_Adresse__c,
                            Punkte_Kontakt__c
                     FROM Data_Quality_Config__c LIMIT 1]) {
                // A null weight (row saved without the field) falls back to
                // the default, same rule as a missing record.
                wBranche  = row.Punkte_Branche__c  == null ? DEFAULT_WEIGHT : row.Punkte_Branche__c.intValue();
                wWebsite  = row.Punkte_Website__c  == null ? DEFAULT_WEIGHT : row.Punkte_Website__c.intValue();
                wTelefon  = row.Punkte_Telefon__c  == null ? DEFAULT_WEIGHT : row.Punkte_Telefon__c.intValue();
                wAdresse  = row.Punkte_Adresse__c  == null ? DEFAULT_WEIGHT : row.Punkte_Adresse__c.intValue();
                wKontakt  = row.Punkte_Kontakt__c  == null ? DEFAULT_WEIGHT : row.Punkte_Kontakt__c.intValue();
            }
        } catch (Exception e) {
            loadFailed = true;
        }
    }

    /**
     * Drop the per-transaction cache so the next loadOnce() re-reads. Called
     * by DataQualityConfigTrigger on every insert/update: a changed weight
     * makes the cache stale and the rebuild must see the NEW values (house
     * 516: load-bearing for same-transaction config+rebuild flows).
     */
    public static void invalidate() {
        loaded = false;
        loadFailed = false;
    }

    /** True when the acting user cannot read the config fields at all. */
    private static Boolean configFieldsInvisible() {
        return !Data_Quality_Config__c.Punkte_Branche__c.getDescribe().isAccessible()
            || !Data_Quality_Config__c.Punkte_Kontakt__c.getDescribe().isAccessible();
    }

    /**
     * Compute score + gaps for the given accounts and write them.
     * On config load failure NOTHING is written (the save succeeds).
     */
    public static void computeForAccounts(List<Account> accounts) {
        if (accounts == null || accounts.isEmpty()) {
            return;
        }
        computeInvocations++;
        loadOnce();
        if (loadFailed) {
            // Visible state instead of a crash: no score written, the account/
            // contact save survives, the Rebuilder repairs later.
            return;
        }

        // ONE aggregate query per 200-id chunk for the contact condition
        // (governor: no SOQL in a loop).
        List<Id> ids = new List<Id>();
        for (Account a : accounts) {
            ids.add(a.Id);
        }
        Set<Id> withEmailContact = new Set<Id>();
        // Manual 200-chunks (Apex has no List.sublist; house rule: no SOQL
        // in a loop — one aggregate per chunk).
        List<Id> chunk = new List<Id>();
        for (Id accId : ids) {
            chunk.add(accId);
            if (chunk.size() >= 200) {
                withEmailContact.addAll(queryContacts(chunk));
                chunk = new List<Id>();
            }
        }
        if (!chunk.isEmpty()) {
            withEmailContact.addAll(queryContacts(chunk));
        }

        List<Account> write = new List<Account>();
        for (Account a : accounts) {
            Boolean hasBranche  = !String.isBlank(a.Industry);
            Boolean hasWebsite  = !String.isBlank(a.Website);
            Boolean hasTelefon  = !String.isBlank(a.Phone);
            Boolean hasAdresse  = !String.isBlank(a.BillingStreet)
                && !String.isBlank(a.BillingCity)
                && !String.isBlank(a.BillingPostalCode)
                && !String.isBlank(a.BillingCountry);
            Boolean hasKontakt  = withEmailContact.contains(a.Id);

            Integer present = 0;
            Integer total = wBranche + wWebsite + wTelefon + wAdresse + wKontakt;
            if (hasBranche) { present += wBranche; }
            if (hasWebsite) { present += wWebsite; }
            if (hasTelefon) { present += wTelefon; }
            if (hasAdresse) { present += wAdresse; }
            if (hasKontakt) { present += wKontakt; }

            // All weights zero is a Pflege error; guard the division.
            Integer score = total == 0 ? 0
                : clamp(((Decimal) 100 * present / total)
                        .setScale(0, System.RoundingMode.HALF_UP).intValue());
            String gaps = gaps(hasBranche, hasWebsite, hasTelefon,
                               hasAdresse, hasKontakt);

            // Update-storm damping: DML only on a real change (design §4).
            boolean scoreChanged = a.Data_Quality_Score__c == null
                || a.Data_Quality_Score__c.intValue() != score;
            String oldGaps = a.Data_Quality_Luecken__c == null ? '' : a.Data_Quality_Luecken__c;
            boolean gapsChanged = oldGaps != gaps;
            if (scoreChanged || gapsChanged) {
                write.add(new Account(
                    Id = a.Id,
                    Data_Quality_Score__c = score,
                    Data_Quality_Luecken__c = gaps));
            }
        }

        if (write.isEmpty()) {
            return;
        }
        Savepoint scored = Database.setSavepoint();
        writeAttempts++;
        try {
            update write; // ONE bulkified statement
        } catch (Exception e) {
            // An unrelated rule/lock refused the write: roll the statement back
            // so no account ends up half-written and the triggering save —
            // the account or contact edit itself — continues (house SCRUM-476).
            // SCRUM-529: the reason is RECORDED, not just swallowed — see the
            // diagnostic statics at the top of the class.
            lastWriteFailure = e.getTypeName() + ': ' + e.getMessage();
            writeFailures++;
            Database.Rollback(scored);
        }
    }

    /**
     * Backfill / full recompute entry point for Anonymous Apex (go-live) and
     * tests. Walks the WHOLE account stock (house Rebuilder pattern) in
     * batches of 200 and calls the same bulkified service. Idempotent.
     *
     * @return number of accounts processed
     */
    public static Integer recomputeAll() {
        Integer processed = 0;
        Id lastId = null;
        while (true) {
            List<Account> batch = [
                SELECT Id, Industry, Website, Phone, BillingStreet,
                       BillingCity, BillingPostalCode, BillingCountry,
                       Data_Quality_Score__c, Data_Quality_Luecken__c
                FROM Account
                WHERE Id > :lastId
                ORDER BY Id
                LIMIT 200
            ];
            if (batch.isEmpty()) {
                break;
            }
            lastId = batch[batch.size() - 1].Id;
            computeForAccounts(batch);
            processed += batch.size();
            if (Limits.getLimitQueryRows() - Limits.getQueryRows() < 200) {
                // Governor guard: never spin into the SOQL row limit.
                break;
            }
        }
        return processed;
    }

    /** ONE aggregate query for one chunk of account ids (no SOQL in a loop). */
    private static Set<Id> queryContacts(List<Id> chunk) {
        Set<Id> result = new Set<Id>();
        for (AggregateResult ar : [
                SELECT AccountId, COUNT(Id) cnt
                FROM Contact
                WHERE AccountId IN :chunk AND Email != null
                GROUP BY AccountId]) {
            result.add((Id) ar.get('AccountId'));
        }
        return result;
    }

    /** Clamp to [0,100] — AC1 guaranteed even if weights sum oddly. */
    public static Integer clamp(Integer raw) {
        if (raw == null) {
            return MIN_SCORE;
        }
        if (raw < MIN_SCORE) {
            return MIN_SCORE;
        }
        if (raw > MAX_SCORE) {
            return MAX_SCORE;
        }
        return raw;
    }

    /**
     * Gaps list (design §2): German labels of the MISSING elements,
     * comma-separated ("Branche, Telefon, Rechnungsadresse"); empty string
     * when all five are present. <= 255 chars by construction (five short
     * labels + separators).
     */
    public static String gaps(Boolean hasBranche, Boolean hasWebsite,
                              Boolean hasTelefon, Boolean hasAdresse,
                              Boolean hasKontakt) {
        List<String> missing = new List<String>();
        if (!hasBranche) { missing.add(L_BRANCHE); }
        if (!hasWebsite) { missing.add(L_WEBSITE); }
        if (!hasTelefon) { missing.add(L_TELEFON); }
        if (!hasAdresse) { missing.add(L_ADRESSE); }
        if (!hasKontakt) { missing.add(L_KONTAKT); }
        return String.join(missing, ', ');
    }
}