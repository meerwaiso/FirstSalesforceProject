/**
 * [SCRUM-487] The two-day takeover sweep: a lead an automatically assigned
 * colleague has not contacted within two working days (counted from
 * Created, AC15) is handed to the next colleague of its region (AC11), or —
 * after two such moves (AC12) — to the fallback person.
 *
 * D-5: never an exception. The house trap (SCRUM-449: 17/17 green, 0 of 13
 * records flagged) makes "deployed" a passing test; this class logs what it
 * saw and how many rows it wrote, and the test asserts the WRITTEN COUNT of
 * the marker fields, never a log row.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public without sharing class LeadOwnerTakeoverBatch
    implements Database.Batchable<SObject>, Database.Stateful {

    // AC4: the batch size must be injectable so the test can force >1 chunk
    // (M15: no test may fake a bulk insert).
    public static final Integer DEFAULT_BATCH_SIZE = 200;
    @testVisible
    private final Integer batchSize;
    @testVisible
    private final Date asOf;
    @testVisible
    private Integer leadsSeen = 0;
    @testVisible
    private Integer rowsWritten = 0;
    @testVisible
    private Integer terminalSkips = 0;
    @testVisible
    private Integer failedChunks = 0;
    // D-5 measurement hooks: which decision path a record took. Without these
    // a sweep that writes nothing is indistinguishable from a sweep that found
    // nothing (SCRUM-449's trap).
    @testVisible
    private Integer skipNotDistributed = 0;
    @testVisible
    private Integer skipNoCandidate = 0;
    @testVisible
    private Integer skipSameOwner = 0;
    // the message of the last chunk failure: a swallowed exception must be
    // readable by the test, otherwise "the sweep ran" is unfalsifiable (D-5)
    @testVisible
    private String lastChunkError;

    public LeadOwnerTakeoverBatch() {
        this(DEFAULT_BATCH_SIZE, Date.today());
    }

    public LeadOwnerTakeoverBatch(Integer batchSizeArg, Date asOfArg) {
        batchSize = (batchSizeArg == null || batchSizeArg < 1)
            ? DEFAULT_BATCH_SIZE : batchSizeArg;
        asOf = (asOfArg == null) ? Date.today() : asOfArg;
    }

    /**
     * AC13: only automatically assigned leads are ever touched. The WHERE
     * carries the hard conditions; the eligibility tests are Apex-side because
     * the region table and the absences are Apex data (M7: Lead has neither a
     * region nor an Absence object to filter on).
     */
    // The house builds the locator SQL by concatenation (SalesDepartureHandoverBatch
    // SCRUM-483): a bind for a Date would compare a midnight Date against CreatedDate
    // and drop the same-day records (memory: boundary = next-day start, strict <).
    private String candidateQuery() {
        Date since = asOf.addDays(
            -LeadOwnerDistributionConfig.LOOKBACK_CALENDAR_DAYS);
        String sinceLit = String.valueOf(since) + 'T00:00:00Z';
        String openIn = '(\''
            + LeadOwnerDistributionConfig.OPEN_STATUSES[0] + '\', \''
            + LeadOwnerDistributionConfig.OPEN_STATUSES[1] + '\')';
        return 'SELECT Id, OwnerId, CreatedDate, Last_Attempt_Date__c, Status,'
            + ' PostalCode, Owner_Distributed__c, Owner_Distribution__c,'
            + ' Takeover_Count__c, Owner_Prev__c, Owner_Change_On__c'
            + ' FROM Lead'
            + ' WHERE CreatedDate >= ' + sinceLit
            + ' AND Owner_Distributed__c = true'
            + ' AND Status IN ' + openIn
            + ' AND Last_Attempt_Date__c = NULL'
            + ' AND OwnerId != NULL'
            + ' ORDER BY Id';
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator(candidateQuery());
    }

    public void execute(Database.BatchableContext ctx, List<Lead> records) {
        Date today = asOf;
        try {
            LeadOwnerDistributionConfig.loadOnce();
            LeadOwnerDistributionConfig.seedCounts();
            if (LeadOwnerDistributionConfig.loadFailed) {
                return; // a config no one can read decides nothing (ADR-8)
            }

            List<SObject> toWrite = new List<SObject>();
            for (SObject so : records) {
                Lead c = (Lead) so;
                if (c == null || c.Id == null || c.OwnerId == null) {
                    continue;
                }
                leadsSeen++;

                if (c.Takeover_Count__c != null
                    && c.Takeover_Count__c.intValue() >= 3) {
                    terminalSkips++;
                    continue; // AC12: already handed to the fallback person
                }

                // AC15: two working days from CREATED, not from the last move.
                // Datetime.date() is the Date part (there is no normalizeToDate).
                Date created = (c.CreatedDate == null)
                    ? null : c.CreatedDate.date();
                if (created == null) {
                    continue;
                }
                if (LeadOwnerDistributionConfig.workingDaysBetween(
                        created, today)
                        < LeadOwnerDistributionConfig.TAKEOVER_WORKING_DAYS) {
                    continue;
                }

                // AC14 guard, re-read at save time: an owner move with a
                // hand mark (Owner_Distributed__c = false) was already stored
                // by markHandMove; a hand move WITHOUT a mark (a pre-existing
                // lead) is still protected by the record's own flag.
                if (!c.Owner_Distributed__c) {
                    skipNotDistributed++;
                    continue;
                }

                Id currentOwner = c.OwnerId;
                String region =
                    LeadOwnerDistributionService.resolveRegion(c.PostalCode);

                List<Id> eligible = new List<Id>();
                for (DiscountApprovalManager__c row :
                        LeadOwnerDistributionService.membersOfRegion(region)) {
                    if (row == null || row.Rep__c == null
                        || row.Rep__c == currentOwner) {
                        continue;
                    }
                    Id candidate = row.Rep__c;
                    if (LeadOwnerDistributionService.absentOn(candidate, today)) {
                        continue;
                    }
                    if (LeadOwnerDistributionService.atCapacity(candidate)) {
                        continue;
                    }
                    eligible.add(candidate);
                }

                boolean terminal = c.Takeover_Count__c != null
                    && c.Takeover_Count__c.intValue()
                        >= LeadOwnerDistributionConfig.TAKEOVER_MAX_MOVES;

                Id chosen = null;
                String reason = null;
                if (terminal) {
                    // AC12: after the second move the fallback person holds it.
                    chosen = LeadOwnerDistributionConfig.fallbackUserId;
                    reason = LeadOwnerDistributionConfig.REASON_TAKEOVER_LIMIT;
                } else {
                    chosen = eligible.isEmpty()
                        ? LeadOwnerDistributionConfig.fallbackUserId
                        : LeadOwnerDistributionService.pickLeastLoaded(eligible);
                    reason = LeadOwnerDistributionConfig.REASON_TWO_DAY_RULE;
                }

                if (chosen == null) {
                    skipNoCandidate++;
                    continue;
                }
                if (chosen == currentOwner) {
                    skipSameOwner++;
                    continue; // idempotent: a second sweep writes nothing
                }

                // Fresh sObject for the write (house pitfall SCRUM-459: `update`
                // rewrites every cached field of a stale sObject).
                Lead w = new Lead();
                w.Id = c.Id;
                w.OwnerId = chosen;
                w.Owner_Prev__c = currentOwner;
                w.Owner_Change_On__c = Datetime.now();
                w.Owner_Distribution__c = reason;
                w.Takeover_Count__c = Integer.valueOf(
                    (c.Takeover_Count__c == null ? 0
                        : c.Takeover_Count__c.intValue()) + 1);
                w.Owner_Distributed__c = true;
                toWrite.add(w);
            }

            if (!toWrite.isEmpty()) {
                // A-3: to the trigger's beforeUpdate half this write would look
                // like a hand move (AC13). House flag pattern: isReceiving.
                LeadOwnerDistributionService.automaticMoveInProgress = true;
                try {
                    // D-7: a chunked update, never one DML call for the sweep.
                    // D-4: a PLAIN Update statement — it throws on a record-level
                    // error instead of swallowing it, and the catch below counts the
                    // chunk as failed (measured: this release has neither
                    // Database.SaveResult nor Database.UpdateResult).
                    Update toWrite;
                    rowsWritten += toWrite.size();
                } catch (Exception writeError) {
                    failedChunks++;
                    lastChunkError = writeError.getMessage();
                    System.debug('SCRUM-487 takeover write failed: '
                        + writeError.getMessage());
                } finally {
                    LeadOwnerDistributionService.automaticMoveInProgress = false;
                }
            }
        } catch (Exception e) {
            // D-5: a failing chunk must not abort the sweep, and must never
            // rethrow into the scheduler.
            failedChunks++;
            lastChunkError = e.getMessage();
            System.debug('SCRUM-487 takeover chunk failed: '
                + e.getMessage());
        }
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug('SCRUM-487 takeover: seen=' + leadsSeen
            + ' written=' + rowsWritten
            + ' terminalSkips=' + terminalSkips
            + ' failedChunks=' + failedChunks);
    }
}
