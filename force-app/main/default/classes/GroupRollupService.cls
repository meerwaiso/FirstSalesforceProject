/**
 * [SCRUM-521] GroupRollupService — the ONE definition of the group figures.
 *
 * recalc(affectedAccountIds) walks the account hierarchy (ParentId — NOT
 * ParentAccountId, the name verified against this org by describe + SOQL),
 * recomputes for every member of every affected root subtree:
 *   - own figures: won revenue last 12 months (IsWon AND CloseDate >= cutoff),
 *     open pipeline (IsClosed = false, any close date)
 *   - group figures: the same two sums over the WHOLE subtree, identical on
 *     every member (design: "topmost shows whole-group total")
 *   - Descendant_Count__c: all descendants of the root, excluding the root
 *   - Percent_of_Threshold__c + Is_Key_Account_Group__c from the global
 *     threshold (GroupThresholdConfig); skipped when the config is
 *     unreadable or null/0 (loadFailed / null threshold -> no marking writes)
 *
 * Governor (design): level-wise ancestor walks and subtree BFS with IN binds
 * (no SOQL in loops), exactly 2 aggregate SOQL per call for the figures,
 * DML in chunks of 200 with allOrFalse — one broken record never stops a
 * group. Depth cap 100 with visited sets; exceeding it logs a WARN.
 *
 * Write-only-on-change (house SCRUM-507): repeated runs stay quiet, and the
 * Account trigger only re-enqueues on ParentId changes — rollup DML here can
 * never re-trigger the recalc.
 *
 * Runs async (Queueable/Batch = no acting user), so the rollup fields need
 * READ FLS for users, never Edit (PO CRUD matrix: system-calculated).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public without sharing class GroupRollupService {

    /** Ancestor-walk / subtree-BFS depth cap (design). */
    public static final Integer DEPTH_CAP = 100;

    /** DML chunk size (design: chunks of 200, allOrFalse). */
    public static final Integer DML_CHUNK = 50; // house SCRUM-497: the O(n^2) duplicate guard blows the CPU limit at ~200-account update contexts (measured ac8, run 2)

    /** Queueable payload chunk (design: 2000 ids per job, chained). */
    public static final Integer JOB_CHUNK = 2000;

    /**
     * Recompute own + group figures and markings for every subtree that
     * contains one of the affected accounts. Safe to call repeatedly.
     */
    public static void recalc(Set<Id> affectedAccountIds) {
        if (affectedAccountIds == null || affectedAccountIds.isEmpty()) {
            return;
        }
        GroupThresholdConfig.loadOnce();

        Map<Id, Id> parentOf = loadAncestors(affectedAccountIds);
        Set<Id> roots = findRoots(affectedAccountIds, parentOf);
        Map<Id, Set<Id>> subtreeByRoot = loadSubtrees(roots);

        Map<Id, Id> rootOf = new Map<Id, Id>();
        Set<Id> allMembers = new Set<Id>();
        for (Id root : subtreeByRoot.keySet()) {
            for (Id m : subtreeByRoot.get(root)) {
                rootOf.put(m, root);
                allMembers.add(m);
            }
        }
        if (allMembers.isEmpty()) {
            return;
        }

        Map<Id, Decimal> ownWon = new Map<Id, Decimal>();
        Map<Id, Decimal> ownOpen = new Map<Id, Decimal>();
        loadOwnFigures(allMembers, ownWon, ownOpen);

        Map<Id, Decimal> groupWon = new Map<Id, Decimal>();
        Map<Id, Decimal> groupOpen = new Map<Id, Decimal>();
        Map<Id, Integer> descCount = new Map<Id, Integer>();
        for (Id root : subtreeByRoot.keySet()) {
            Decimal w = 0;
            Decimal o = 0;
            for (Id m : subtreeByRoot.get(root)) {
                w += ownWon.containsKey(m) ? ownWon.get(m) : 0;
                o += ownOpen.containsKey(m) ? ownOpen.get(m) : 0;
            }
            groupWon.put(root, w);
            groupOpen.put(root, o);
            descCount.put(root, subtreeByRoot.get(root).size() - 1);
        }

        applyUpdates(rootOf, ownWon, ownOpen, groupWon, groupOpen, descCount);
    }

    // ---------------------------------------------------------------- steps

    /**
     * Ancestor chains of all affected accounts, level-wise (one query per
     * level, no SOQL in loops). parentOf maps every known child to its
     * parent; a parent with no entry-or-null ParentId is a root. Legacy
     * cycles in the stock cannot loop: the walk stops at unknown depth cap.
     */
    private static Map<Id, Id> loadAncestors(Set<Id> affectedAccountIds) {
        Map<Id, Id> parentOf = new Map<Id, Id>();
        Set<Id> toResolve = new Set<Id>();
        for (Account a : [SELECT Id, ParentId FROM Account
                          WHERE Id IN :affectedAccountIds]) {
            if (a.ParentId != null) {
                parentOf.put(a.Id, a.ParentId);
                toResolve.add(a.ParentId);
            }
        }
        Integer depth = 0;
        while (!toResolve.isEmpty() && depth < DEPTH_CAP) {
            Set<Id> unknown = new Set<Id>();
            for (Id pid : toResolve) {
                if (!parentOf.containsKey(pid)) {
                    unknown.add(pid);
                }
            }
            toResolve.clear();
            if (unknown.isEmpty()) {
                break;
            }
            for (Account p : [SELECT Id, ParentId FROM Account
                              WHERE Id IN :unknown]) {
                parentOf.put(p.Id, p.ParentId);
                if (p.ParentId != null) {
                    toResolve.add(p.ParentId);
                }
            }
            depth++;
        }
        if (depth >= DEPTH_CAP && !toResolve.isEmpty()) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-521 ancestor walk hit depth cap ' + DEPTH_CAP);
        }
        return parentOf;
    }

    /** Topmost ancestor of every affected account (deduplicated). */
    private static Set<Id> findRoots(Set<Id> affectedAccountIds,
                                     Map<Id, Id> parentOf) {
        Set<Id> roots = new Set<Id>();
        for (Id aid : affectedAccountIds) {
            Id cur = aid;
            Set<Id> walked = new Set<Id>{ aid };
            while (true) {
                Id p = parentOf.containsKey(cur) ? parentOf.get(cur) : null;
                if (p == null) {
                    break; // cur is the root
                }
                if (!walked.add(p)) {
                    break; // legacy cycle: stop, treat p as root
                }
                cur = p;
            }
            roots.add(cur);
        }
        return roots;
    }

    /**
     * Full member set per root, level-wise BFS over ParentId IN :level.
     * An account already assigned to another root (legacy cycle) is skipped
     * with a WARN — it stays with its first root.
     */
    private static Map<Id, Set<Id>> loadSubtrees(Set<Id> roots) {
        Map<Id, Set<Id>> subtreeByRoot = new Map<Id, Set<Id>>();
        Map<Id, Id> assigned = new Map<Id, Id>();
        for (Id root : roots) {
            Set<Id> members = new Set<Id>{ root };
            assigned.put(root, root);
            Set<Id> level = new Set<Id>{ root };
            Integer depth = 0;
            while (!level.isEmpty() && depth < DEPTH_CAP) {
                Set<Id> childLevel = new Set<Id>();
                for (Account c : [SELECT Id FROM Account
                                  WHERE ParentId IN :level]) {
                    if (assigned.containsKey(c.Id)) {
                        System.debug(LoggingLevel.WARN,
                            'SCRUM-521 account ' + c.Id +
                            ' already assigned to another root (legacy cycle?)');
                        continue;
                    }
                    assigned.put(c.Id, root);
                    childLevel.add(c.Id);
                    members.add(c.Id);
                }
                level = childLevel;
                depth++;
            }
            if (depth >= DEPTH_CAP && !level.isEmpty()) {
                System.debug(LoggingLevel.WARN,
                    'SCRUM-521 subtree BFS hit depth cap for root ' + root);
            }
            subtreeByRoot.put(root, members);
        }
        return subtreeByRoot;
    }

    /** Exactly 2 aggregate SOQL for the whole call (design step 1). */
    private static void loadOwnFigures(Set<Id> memberIds,
                                       Map<Id, Decimal> ownWon,
                                       Map<Id, Decimal> ownOpen) {
        Date cutoff = Date.today().addMonths(-12);
        for (AggregateResult ar : [
            SELECT AccountId aid, SUM(Amount) total
            FROM Opportunity
            WHERE AccountId IN :memberIds
              AND IsWon = true
              AND CloseDate >= :cutoff
            GROUP BY AccountId
        ]) {
            ownWon.put((Id) ar.get('aid'), (Decimal) ar.get('total'));
        }
        for (AggregateResult ar : [
            SELECT AccountId aid, SUM(Amount) total
            FROM Opportunity
            WHERE AccountId IN :memberIds
              AND IsClosed = false
            GROUP BY AccountId
        ]) {
            ownOpen.put((Id) ar.get('aid'), (Decimal) ar.get('total'));
        }
    }

    /**
     * Build and apply the updates: only fields that really change are
     * written (house 507 setScale comparison); marking is skipped entirely
     * when the threshold is unreadable (loadFailed) or null/0.
     */
    private static void applyUpdates(Map<Id, Id> rootOf,
                                     Map<Id, Decimal> ownWon,
                                     Map<Id, Decimal> ownOpen,
                                     Map<Id, Decimal> groupWon,
                                     Map<Id, Decimal> groupOpen,
                                     Map<Id, Integer> descCount) {
        Boolean markingEnabled = !GroupThresholdConfig.loadFailed
            && GroupThresholdConfig.threshold != null
            && GroupThresholdConfig.threshold > 0;
        Decimal threshold = markingEnabled ? GroupThresholdConfig.threshold : null;

        List<Account> toUpdate = new List<Account>();
        Set<Id> rootIds = rootOf.keySet(); // keySet() is NOT bindable
        for (Account a : [
            SELECT Id, Own_Won_Revenue_12M__c, Own_Open_Pipeline__c,
                   Group_Won_Revenue_12M__c, Group_Open_Pipeline__c,
                   Descendant_Count__c, Is_Key_Account_Group__c,
                   Percent_of_Threshold__c
            FROM Account
            WHERE Id IN :rootIds
        ]) {
            Id root = rootOf.get(a.Id);
            Account upd = new Account(Id = a.Id);
            Boolean dirty = false;

            Decimal won = ownWon.containsKey(a.Id) ? ownWon.get(a.Id) : 0;
            Decimal open = ownOpen.containsKey(a.Id) ? ownOpen.get(a.Id) : 0;
            if (!moneyEq(a.Own_Won_Revenue_12M__c, won)) {
                upd.Own_Won_Revenue_12M__c = won;
                dirty = true;
            }
            if (!moneyEq(a.Own_Open_Pipeline__c, open)) {
                upd.Own_Open_Pipeline__c = open;
                dirty = true;
            }
            Decimal gw = groupWon.get(root);
            Decimal go = groupOpen.get(root);
            if (!moneyEq(a.Group_Won_Revenue_12M__c, gw)) {
                upd.Group_Won_Revenue_12M__c = gw;
                dirty = true;
            }
            if (!moneyEq(a.Group_Open_Pipeline__c, go)) {
                upd.Group_Open_Pipeline__c = go;
                dirty = true;
            }
            Integer dc = descCount.get(root);
            if (a.Descendant_Count__c != dc) {
                upd.Descendant_Count__c = dc;
                dirty = true;
            }
            if (markingEnabled) {
                Decimal pct = (gw / threshold * 100)
                    .setScale(1, System.RoundingMode.HALF_UP);
                if (!numEq(a.Percent_of_Threshold__c, pct)) {
                    upd.Percent_of_Threshold__c = pct;
                    dirty = true;
                }
                Boolean flag = gw > threshold;
                if (a.Is_Key_Account_Group__c != flag) {
                    upd.Is_Key_Account_Group__c = flag;
                    dirty = true;
                }
            }
            if (dirty) {
                toUpdate.add(upd);
            }
        }

        Integer failures = 0;
        for (Integer i = 0; i < toUpdate.size(); i += DML_CHUNK) {
            Integer endIdx = Math.min(i + DML_CHUNK, toUpdate.size());
            List<Account> chunk = new List<Account>();
            for (Integer j = i; j < endIdx; j++) {
                chunk.add(toUpdate.get(j));
            }
            for (Database.SaveResult r : Database.update(chunk, false)) {
                if (!r.isSuccess()) {
                    failures++;
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-521 rollup update failed: ' + r.getErrors());
                }
            }
        }
        if (failures > 0) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-521 recalc: ' + failures + ' record updates failed.');
        }
    }

    /** Currency compare at field scale (house 507); null-safe. */
    private static Boolean moneyEq(Decimal current, Decimal target) {
        Decimal c = current == null ? 0 : current;
        Decimal t = target == null ? 0 : target;
        return c.setScale(2) == t.setScale(2);
    }

    /** Number compare at field scale; null-safe. */
    private static Boolean numEq(Decimal current, Decimal target) {
        Decimal c = current == null ? 0 : current;
        Decimal t = target == null ? 0 : target;
        return c.setScale(1) == t.setScale(1);
    }
}