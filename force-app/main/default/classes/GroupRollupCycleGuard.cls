/**
 * [SCRUM-521] GroupRollupCycleGuard — bulkified cycle prevention for the
 * Account before-update trigger (design: "Zyklusverhinderung").
 *
 * An account can never become its own parent, directly (self-parent) or
 * through several levels. Users get a clear German addError message; the
 * save is rejected.
 *
 * Bulk: all proposed ParentId values are collected once, ancestor chains
 * are walked level-wise with IN binds (no SOQL in loops, depth cap 20 —
 * Rev 2 §5: well below the 100-query transaction budget, which is shared
 * with every other trigger in the transaction),
 * then every changed account walks up from its NEW parent — if the walk
 * reaches the account's own Id, it is a cycle.
 *
 * Two correctness details:
 *  - The walk uses PROPOSED parents for accounts changed in this same
 *    transaction (a batch that swaps two parents simultaneously must not
 *    see only the stale DB state and miss the new cycle).
 *  - A legacy cycle already in the stock cannot loop the walk (visited
 *    set) and does not produce false errors for unrelated accounts.
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public with sharing class GroupRollupCycleGuard {

    /**
     * Max ancestor queries per trigger invocation. Rev 2 §5: 20, not 100 —
     * the 100-query transaction budget is shared with every other trigger
     * that fires in the same transaction.
     */
    private static final Integer DEPTH_CAP = 20;

    public static void handleBeforeUpdate(List<Account> newAccounts,
                                          Map<Id, Account> oldMap) {
        // Accounts whose ParentId actually changes; proposed value per id
        // (null = reparent to root).
        Map<Id, Id> proposed = new Map<Id, Id>();
        Set<Id> proposedParents = new Set<Id>();
        for (Account a : newAccounts) {
            Account old = oldMap.get(a.Id);
            if (old != null && old.ParentId != a.ParentId) {
                proposed.put(a.Id, a.ParentId);
                if (a.ParentId != null) {
                    proposedParents.add(a.ParentId);
                }
            }
        }
        if (proposed.isEmpty()) {
            return;
        }

        // Ancestor map over the proposed parents, level-wise. parentOf
        // holds DB state; `proposed` overrides it for accounts changed in
        // this transaction (see class comment).
        Map<Id, Id> parentOf = new Map<Id, Id>();
        Set<Id> level = proposedParents;
        Integer depth = 0;
        while (!level.isEmpty() && depth < DEPTH_CAP) {
            Set<Id> nextLevel = new Set<Id>();
            for (Account p : [SELECT Id, ParentId FROM Account
                              WHERE Id IN :level]) {
                parentOf.put(p.Id, p.ParentId);
                Id eff = proposed.containsKey(p.Id)
                    ? proposed.get(p.Id)
                    : p.ParentId;
                if (eff != null && !parentOf.containsKey(eff)) {
                    nextLevel.add(eff);
                }
            }
            level = nextLevel;
            depth++;
        }
        if (depth >= DEPTH_CAP && !level.isEmpty()) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-521 cycle guard hit depth cap ' + DEPTH_CAP);
        }

        // Walk up from each changed account's NEW parent. Self-parent is
        // just the depth-0 case of this walk (cur == a.Id immediately).
        for (Account a : newAccounts) {
            if (!proposed.containsKey(a.Id) || a.ParentId == null) {
                continue;
            }
            Id cur = a.ParentId;
            Set<Id> walked = new Set<Id>();
            while (cur != null) {
                if (cur == a.Id) {
                    a.addError('Eine Account-Gruppe darf nicht ihr eigener '
                        + 'Vorfahre sein (Zyklus): ' + a.Name);
                    break;
                }
                if (!walked.add(cur)) {
                    break; // legacy cycle elsewhere: stop, no error here
                }
                if (proposed.containsKey(cur)) {
                    cur = proposed.get(cur);
                } else {
                    cur = parentOf.containsKey(cur) ? parentOf.get(cur) : null;
                }
            }
        }
    }
}