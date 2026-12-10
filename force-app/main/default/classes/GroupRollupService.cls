/**
 * [SCRUM-521] GroupRollupService — the ONE definition of the group figures.
 *
 * recalc(affectedAccountIds) walks the account hierarchy (ParentId — NOT
 * ParentAccountId, the name verified against this org by describe + SOQL),
 * recomputes for every member of every affected root subtree:
 *   - own figures: won revenue last 12 months (IsWon AND CloseDate >= cutoff),
 *     open pipeline (IsClosed = false, any close date)
 *   - subtree figures (design Rev 2 §1): the same two sums over the
 *     account's OWN subtree (account + descendants, any depth) — every
 *     account shows its own subtree value, NOT the whole group's total
 *   - Descendant_Count__c: descendants of the account itself (own subtree)
 *   - Percent_of_Threshold__c + Is_Key_Account_Group__c: computed from the
 *     ROOT's subtree total (the group figure) and applied to every member
 *     of the group; skipped when the config is unreadable or null/0
 *     (loadFailed / null threshold -> no marking writes)
 *
 * Governor (design): level-wise ancestor walks and subtree BFS with IN binds
 * (no SOQL in loops), exactly 2 aggregate SOQL per call for the figures,
 * DML in chunks of 50 with allOrFalse (house SCRUM-497: the O(n^2)
 * duplicate guard), depth cap 50 with visited sets; exceeding it logs a
 * WARN (Rev 2 §5: the 100-query budget is shared with every other trigger
 * in the transaction).
 *
 * Write-only-on-change (house SCRUM-507): repeated runs stay quiet, and the
 * Account trigger only re-enqueues on ParentId changes — rollup DML here can
 * never re-trigger the recalc.
 *
 * SYSTEM_MODE (design Rev 2 §4, API 67 user mode): Queueable/Batch run in
 * the ENQUEUING user's context, so every rollup query and the rollup DML
 * carry SYSTEM_MODE — the writes land even when the acting user holds
 * Read-FLS only (PO CRUD matrix: system-calculated, never manual Edit).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public without sharing class GroupRollupService {

    /**
     * Ancestor-walk / subtree-BFS depth cap. Rev 2 §5: 50, not 100 — the
     * 100-query transaction budget is shared with every other trigger that
     * fires in the same transaction (house opportunity chain included).
     */
    public static final Integer DEPTH_CAP = 50;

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
        // levelsByRoot: BFS levels per root (level 0 = [root]); childToParent:
        // every member's parent link inside its own subtree — the input for
        // the bottom-up per-account aggregation (design Rev 2 §1).
        Map<Id, List<Set<Id>>> levelsByRoot = new Map<Id, List<Set<Id>>>();
        Map<Id, Id> childToParent = new Map<Id, Id>();
        loadSubtrees(roots, levelsByRoot, childToParent);

        Map<Id, Id> rootOf = new Map<Id, Id>();
        Set<Id> allMembers = new Set<Id>();
        for (Id root : levelsByRoot.keySet()) {
            for (Set<Id> level : levelsByRoot.get(root)) {
                for (Id m : level) {
                    rootOf.put(m, root);
                    allMembers.add(m);
                }
            }
        }
        if (allMembers.isEmpty()) {
            return;
        }

        Map<Id, Decimal> ownWon = new Map<Id, Decimal>();
        Map<Id, Decimal> ownOpen = new Map<Id, Decimal>();
        loadOwnFigures(allMembers, ownWon, ownOpen);

        // Per-account subtree values, bottom-up (Rev 2 §1): value(a) =
        // own(a) + sum(value of a's children). Every account ends up with
        // its OWN subtree figure; the root's value is the group total.
        Map<Id, Decimal> subWon = new Map<Id, Decimal>();
        Map<Id, Decimal> subOpen = new Map<Id, Decimal>();
        Map<Id, Integer> descCount = new Map<Id, Integer>();
        for (Id m : allMembers) {
            subWon.put(m, ownWon.containsKey(m) ? ownWon.get(m) : 0);
            subOpen.put(m, ownOpen.containsKey(m) ? ownOpen.get(m) : 0);
            descCount.put(m, 0);
        }
        for (Id root : levelsByRoot.keySet()) {
            List<Set<Id>> levels = levelsByRoot.get(root);
            for (Integer i = levels.size() - 1; i >= 1; i--) {
                for (Id a : levels.get(i)) {
                    Id p = childToParent.get(a);
                    subWon.put(p, subWon.get(p) + subWon.get(a));
                    subOpen.put(p, subOpen.get(p) + subOpen.get(a));
                    descCount.put(p, descCount.get(p) + descCount.get(a) + 1);
                }
            }
        }
        // Group totals = the roots' own subtree values (marking input
        // only). The root IS the levelsByRoot key — no set indexing.
        Map<Id, Decimal> groupWon = new Map<Id, Decimal>();
        for (Id root : levelsByRoot.keySet()) {
            groupWon.put(root, subWon.get(root));
        }

        applyUpdates(rootOf, ownWon, ownOpen, subWon, subOpen,
                      descCount, groupWon);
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
                          WHERE Id IN :affectedAccountIds
                          WITH SYSTEM_MODE]) {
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
                              WHERE Id IN :unknown
                              WITH SYSTEM_MODE]) {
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
     * BFS per root, level-wise over ParentId IN :level. Fills levelsByRoot
     * (level 0 = [root], level i = the children of level i-1) and
     * childToParent (member -> its parent inside the same subtree) — the
     * two inputs of the bottom-up per-account aggregation. An account
     * already assigned to another root (legacy cycle) is skipped with a
     * WARN — it stays with its first root.
     */
    private static void loadSubtrees(Set<Id> roots,
                                     Map<Id, List<Set<Id>>> levelsByRoot,
                                     Map<Id, Id> childToParent) {
        Map<Id, Id> assigned = new Map<Id, Id>();
        for (Id root : roots) {
            List<Set<Id>> levels = new List<Set<Id>>();
            Set<Id> level = new Set<Id>{ root };
            assigned.put(root, root);
            levels.add(level);
            Integer depth = 0;
            while (!level.isEmpty() && depth < DEPTH_CAP) {
                Set<Id> childLevel = new Set<Id>();
                for (Account c : [SELECT Id, ParentId FROM Account
                                  WHERE ParentId IN :level
                                  WITH SYSTEM_MODE]) {
                    if (assigned.containsKey(c.Id)) {
                        System.debug(LoggingLevel.WARN,
                            'SCRUM-521 account ' + c.Id +
                            ' already assigned to another root (legacy cycle?)');
                        continue;
                    }
                    assigned.put(c.Id, root);
                    childToParent.put(c.Id, c.ParentId);
                    childLevel.add(c.Id);
                }
                if (childLevel.isEmpty()) {
                    break;
                }
                levels.add(childLevel);
                level = childLevel;
                depth++;
            }
            if (depth >= DEPTH_CAP && !level.isEmpty()) {
                System.debug(LoggingLevel.WARN,
                    'SCRUM-521 subtree BFS hit depth cap for root ' + root);
            }
            levelsByRoot.put(root, levels);
        }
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
            WITH SYSTEM_MODE
            GROUP BY AccountId
        ]) {
            // Null-sum guard (user correction 2026-12-10): a null Decimal
            // in the map unboxes to a NullPointerException at the bottom-up
            // accumulation (Rev-1 stack: recalc lines 79/80, 93x in the
            // Prod validation). Guard at the ingestion point.
            Decimal w = (Decimal) ar.get('total');
            ownWon.put((Id) ar.get('aid'), w == null ? 0 : w);
        }
        for (AggregateResult ar : [
            SELECT AccountId aid, SUM(Amount) total
            FROM Opportunity
            WHERE AccountId IN :memberIds
              AND IsClosed = false
            WITH SYSTEM_MODE
            GROUP BY AccountId
        ]) {
            Decimal o = (Decimal) ar.get('total');
            ownOpen.put((Id) ar.get('aid'), o == null ? 0 : o);
        }
    }

    /**
     * Build and apply the updates: only fields that really change are
     * written (house 507 setScale comparison); marking is skipped entirely
     * when the threshold is unreadable (loadFailed) or null/0.
     *
     * Rev 2 §1: Group_* and Descendant_Count carry the account's OWN
     * subtree values; only Percent_of_Threshold__c and
     * Is_Key_Account_Group__c are computed from the root's (group) total
     * and applied to every member. Rev 2 §4: the read and the DML run in
     * SYSTEM_MODE — the job executes in the enqueuing user's context.
     */
    private static void applyUpdates(Map<Id, Id> rootOf,
                                     Map<Id, Decimal> ownWon,
                                     Map<Id, Decimal> ownOpen,
                                     Map<Id, Decimal> subWon,
                                     Map<Id, Decimal> subOpen,
                                     Map<Id, Integer> descCount,
                                     Map<Id, Decimal> groupWon) {
        Boolean markingEnabled = !GroupThresholdConfig.loadFailed
            && GroupThresholdConfig.threshold != null
            && GroupThresholdConfig.threshold > 0;
        Decimal threshold = markingEnabled ? GroupThresholdConfig.threshold : null;

        List<Account> toUpdate = new List<Account>();
        Set<Id> memberIds = rootOf.keySet(); // keySet() is NOT bindable
        for (Account a : [
            SELECT Id, Own_Won_Revenue_12M__c, Own_Open_Pipeline__c,
                   Group_Won_Revenue_12M__c, Group_Open_Pipeline__c,
                   Descendant_Count__c, Is_Key_Account_Group__c,
                   Percent_of_Threshold__c
            FROM Account
            WHERE Id IN :memberIds
            WITH SYSTEM_MODE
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
            // OWN subtree figures (Rev 2 §1) — not the group total:
            Decimal gw = subWon.containsKey(a.Id) ? subWon.get(a.Id) : 0;
            Decimal go = subOpen.containsKey(a.Id) ? subOpen.get(a.Id) : 0;
            if (!moneyEq(a.Group_Won_Revenue_12M__c, gw)) {
                upd.Group_Won_Revenue_12M__c = gw;
                dirty = true;
            }
            if (!moneyEq(a.Group_Open_Pipeline__c, go)) {
                upd.Group_Open_Pipeline__c = go;
                dirty = true;
            }
            Integer dc = descCount.containsKey(a.Id) ? descCount.get(a.Id) : 0;
            if (a.Descendant_Count__c != dc) {
                upd.Descendant_Count__c = dc;
                dirty = true;
            }
            if (markingEnabled) {
                // Marking runs on the GROUP total (root's subtree), identical
                // on every member (Rev 2 §1):
                Decimal rootWon = groupWon.containsKey(root)
                    ? groupWon.get(root) : 0;
                Decimal pct = (rootWon / threshold * 100)
                    .setScale(1, System.RoundingMode.HALF_UP);
                if (!numEq(a.Percent_of_Threshold__c, pct)) {
                    upd.Percent_of_Threshold__c = pct;
                    dirty = true;
                }
                Boolean flag = rootWon > threshold;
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
            // SYSTEM_MODE (Rev 2 §4): the job runs in the enqueuing user's
            // context; the rollup fields are Read-only for that user.
            for (Database.SaveResult r :
                    Database.update(chunk, false, AccessLevel.SYSTEM_MODE)) {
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