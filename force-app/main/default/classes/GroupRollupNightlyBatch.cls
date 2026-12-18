/**
 * [SCRUM-521 + SCRUM-538] GroupRollupNightlyBatch — ADR-4 (design Rev 2):
 * the nightly full recalculation + SCRUM-538 ADR-9/10: the correction log
 * and the top-20 ranking.
 *
 * "Last twelve months" is a moving window (cutoff = Date.today().addMonths(-12)):
 * deals leave it WITHOUT any record event, so a marking taken yesterday can be
 * wrong today. This batch walks ALL accounts and runs the same
 * GroupRollupService.recalc the triggers enqueue — write-only-on-change keeps
 * reruns quiet, and a group whose deals all fell out of the window loses its
 * marking (AC 6b/14).
 *
 * SCRUM-538 ADR-9 — correction log: recalc hands every stored -> recomputed
 * drift pair back; finish() groups them per root and writes ONE
 * Group_Rollup_Korrection__c record per corrected group (how many accounts,
 * which fields, up to 5 "Firma: Feld alt -> neu" details). A run WITHOUT
 * drift inserts NOTHING — that null-insert run is the no-op proof.
 *
 * SCRUM-538 ADR-10 — ranking: after the aggregation, one SOQL over the root
 * accounts (ParentId = null), in-memory sort by Group_Won_Revenue_12M__c
 * descending, Group_Revenue_Rank__c written ONLY where the rank changed
 * (write-only-on-change, DML chunk 50, SYSTEM_MODE). One run, one full scan.
 *
 * Scheduled nightly at 03:00 (CRON 0 0 3 * * ? — 02:00 SCRUM-388 and 06:00
 * OpportunityOverdue are house-reserved slots) by
 * GroupRollupNightlyScheduler. System.schedule is an ORG step: Test-Org =
 * developer-agent (done for SCRUM-521 with this lineage), Prod-Org =
 * devops-agent at release time.
 *
 * SYSTEM_MODE (Rev 2 §4): the QueryLocator, every rollup write, the
 * correction-log insert and the rank DML run regardless of the acting/
 * enqueuing user's FLS.
 *
 * Batch size 2000 (house full-scan precedent, LeadScoreRebuilder): each
 * chunk re-runs the subtree BFS for its accounts, and larger chunks mean
 * less overlap between consecutive scopes on deep hierarchies.
 *
 * @author developer-agent
 * @date 2026-12-18 (SCRUM-538: correction log + ranking)
 */
// House shape (AccountReactivationBatch): Batchable<SObject> — a
// Database.QueryLocator is Iterable<SObject> and does NOT satisfy
// Iterable<Account> (measured: deploy error 2026-12-10).
public without sharing class GroupRollupNightlyBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 2000;

    /** DML chunk for the correction-log insert and the rank updates. */
    private static final Integer DML_CHUNK = 50;

    private Integer processed = 0;

    /** SCRUM-538 ADR-9: drift pairs of ALL chunks, grouped in finish(). */
    @TestVisible
    private List<GroupRollupService.Drift> drifts =
        new List<GroupRollupService.Drift>();

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // SYSTEM_MODE: the starter (scheduler = no user, or CLI user) may
        // hold no FLS on anything; SELECT Id is standard but the overload
        // is the house pattern (DecisionMakerBackfillBatch).
        return Database.getQueryLocator(
            'SELECT Id FROM Account', AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        Set<Id> ids = new Set<Id>();
        for (Account a : scope) {
            ids.add(a.Id);
        }
        // SCRUM-538: collect drift instead of discarding it — the nightly
        // is the ONE run that writes the correction log.
        GroupRollupService.recalc(ids, drifts);
        processed += scope.size();
    }

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-521 nightly recalc finished, accounts processed='
            + processed);
        writeCorrectionLog();
        assignRanks();
    }

    // ---------------------------------------------------------- SCRUM-538

    /**
     * ADR-9: ONE Group_Rollup_Korrection__c record per corrected group —
     * not per field (a drifting 2000-member group would otherwise write
     * thousands of records; "kurzer Eintrag" is taken literally). No drift
     * -> zero inserts (the no-op proof). SYSTEM_MODE insert per house
     * SCRUM-505: every mechanism write path carries an explicit access
     * level because API 67 DML runs in the enqueuing user's mode.
     */
    private void writeCorrectionLog() {
        if (drifts == null || drifts.isEmpty()) {
            return;
        }
        Map<Id, List<GroupRollupService.Drift>> byRoot =
            new Map<Id, List<GroupRollupService.Drift>>();
        for (GroupRollupService.Drift d : drifts) {
            if (!byRoot.containsKey(d.rootId)) {
                byRoot.put(d.rootId, new List<GroupRollupService.Drift>());
            }
            byRoot.get(d.rootId).add(d);
        }
        List<Group_Rollup_Korrection__c> logs =
            new List<Group_Rollup_Korrection__c>();
        for (Id root : byRoot.keySet()) {
            List<GroupRollupService.Drift> groupDrift = byRoot.get(root);
            Set<Id> accounts = new Set<Id>();
            Set<String> fields = new Set<String>();
            for (GroupRollupService.Drift d : groupDrift) {
                accounts.add(d.accountId);
                fields.add(d.fieldApiName);
            }
            Group_Rollup_Korrection__c log =
                new Group_Rollup_Korrection__c();
            log.Root_Account__c = root;
            log.Run_Date__c = Date.today();
            log.Corrected_Accounts__c = accounts.size();
            log.Corrected_Fields__c = truncate(String.join(
                new List<String>(fields), ', '), 255);
            log.Detail__c = buildDetail(groupDrift);
            logs.add(log);
        }
        for (Integer i = 0; i < logs.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, logs.size());
            // House chunking (OpportunityRiskService:387): Apex has no
            // List.sublist — manual buffer.
            List<Group_Rollup_Korrection__c> chunk =
                new List<Group_Rollup_Korrection__c>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(logs.get(j));
            }
            for (Database.SaveResult r : Database.insert(
                    chunk, false, AccessLevel.SYSTEM_MODE)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-538 correction log insert failed: '
                        + r.getErrors());
                }
            }
        }
        System.debug(LoggingLevel.INFO,
            'SCRUM-538 nightly correction log: ' + logs.size()
            + ' corrected group(s) written');
    }

    /** Max 5 "Firma: Feld alt -> neu" lines, else "... +N weitere" (<=255). */
    private String buildDetail(List<GroupRollupService.Drift> groupDrift) {
        List<String> lines = new List<String>();
        Integer shown = 0;
        for (GroupRollupService.Drift d : groupDrift) {
            if (shown >= 5) {
                break;
            }
            lines.add(d.accountName + ': ' + d.fieldApiName + ' '
                + fmt(d.oldValue) + ' -> ' + fmt(d.newValue));
            shown++;
        }
        String detail = String.join(lines, '; ');
        Integer rest = groupDrift.size() - shown;
        if (rest > 0) {
            detail += '; ... +' + rest + ' weitere';
        }
        return truncate(detail, 255);
    }

    /**
     * ADR-10: rank the root accounts by Group_Won_Revenue_12M__c descending
     * (one SOQL, in-memory sort) and write Group_Revenue_Rank__c ONLY where
     * the rank changed — write-only-on-change keeps reruns quiet. Ties are
     * broken by Id so reruns are deterministic. Roots only (ParentId =
     * null); the Top20 report filters Is_Group_Root__c + the rank.
     */
    private void assignRanks() {
        List<Account> roots = [
            SELECT Id, Group_Won_Revenue_12M__c, Group_Revenue_Rank__c
            FROM Account
            WHERE ParentId = null
            WITH SYSTEM_MODE
        ];
        if (roots.isEmpty()) {
            return;
        }
        // Wrapper list + Comparable: Apex sorts sObject lists by Id only and
        // has no custom comparator — the revenue sort lives in RankEntry.
        List<RankEntry> entries = new List<RankEntry>();
        for (Account r : roots) {
            entries.add(new RankEntry(
                r.Id,
                r.Group_Won_Revenue_12M__c == null
                    ? 0 : r.Group_Won_Revenue_12M__c,
                r.Group_Revenue_Rank__c));
        }
        entries.sort();
        List<Account> toUpdate = new List<Account>();
        Integer rank = 0;
        for (RankEntry e : entries) {
            rank++;
            if (e.storedRank == null || e.storedRank.intValue() != rank) {
                toUpdate.add(new Account(
                    Id = e.id, Group_Revenue_Rank__c = rank));
            }
        }
        Integer failures = 0;
        for (Integer i = 0; i < toUpdate.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, toUpdate.size());
            // House chunking: Apex has no List.sublist — manual buffer.
            List<Account> rankChunk = new List<Account>();
            for (Integer j = i; j < endIdx; j++) {
                rankChunk.add(toUpdate.get(j));
            }
            for (Database.SaveResult sr : Database.update(
                    rankChunk, false, AccessLevel.SYSTEM_MODE)) {
                if (!sr.isSuccess()) {
                    failures++;
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-538 rank update failed: ' + sr.getErrors());
                }
            }
        }
        System.debug(LoggingLevel.INFO,
            'SCRUM-538 nightly ranks assigned: ' + toUpdate.size()
            + ' root(s) written, ' + failures + ' failure(s)');
    }

    /** Revenue descending, Id ascending as deterministic tie-break. */
    private class RankEntry implements Comparable {
        final Id id;
        final Decimal rev;
        final Decimal storedRank;
        RankEntry(Id id, Decimal rev, Decimal storedRank) {
            this.id = id;
            this.rev = rev;
            this.storedRank = storedRank;
        }
        public Integer compareTo(Object other) {
            RankEntry o = (RankEntry) other;
            if (rev != o.rev) {
                return rev > o.rev ? -1 : 1; // descending by revenue
            }
            // Id tie-break via String: Apex relational operators do not
            // apply to the Id type — String.valueOf keeps it deterministic
            // (15/18-char keys sort lexicographically).
            String a = String.valueOf(id);
            String b = String.valueOf(o.id);
            return a < b ? -1 : (a.equals(b) ? 0 : 1);
        }
    }

    private static String fmt(Decimal d) {
        return (d == null ? 0 : d).toPlainString();
    }

    private static String truncate(String s, Integer maxLen) {
        return s == null || s.length() <= maxLen ? s : s.left(maxLen);
    }
}