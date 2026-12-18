/**
 * [SCRUM-521 + SCRUM-538] GroupRollupCycleGuard — bulkified cycle prevention
 * for the Account before-update trigger (design 521: "Zyklusverhinderung";
 * 538 ADR-5: the rejection message must NAME the companies involved).
 *
 * An account can never become its own parent, directly (self-parent) or
 * through several levels. Users get a clear German addError message that
 * walks the company chain (A → B → C) and stays within the 255-character
 * house limit (a longer chain keeps the LAST names with a leading '…' —
 * an addError over 255 characters would take the whole DML block down).
 *
 * Bulk: all proposed ParentId values are collected once, ancestor chains
 * are walked level-wise with IN binds (no SOQL in loops, depth cap 20 —
 * Rev 2 §5: well below the 100-query transaction budget, which is shared
 * with every other trigger in the transaction; the level query carries
 * Name too since SCRUM-538 — one column more, same SOQL),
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
 * @date 2026-12-18 (SCRUM-538 ADR-5: chain names in the rejection)
 */
public with sharing class GroupRollupCycleGuard {

    /**
     * Max ancestor queries per trigger invocation. Rev 2 §5: 20, not 100 —
     * the 100-query transaction budget is shared with every other trigger
     * that fires in the same transaction.
     */
    private static final Integer DEPTH_CAP = 20;

    /** House limit for addError messages (SCRUM-521 notes, measured). */
    private static final Integer MSG_LIMIT = 255;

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
        // this transaction (see class comment). SCRUM-538 ADR-5: the same
        // level query carries Name — one column more, no extra SOQL — so
        // the rejection can name every company of the chain.
        Map<Id, Id> parentOf = new Map<Id, Id>();
        Map<Id, String> nameOf = new Map<Id, String>();
        for (Account a : newAccounts) {
            nameOf.put(a.Id, a.Name); // proposed name wins over DB state
        }
        Set<Id> level = proposedParents;
        Integer depth = 0;
        while (!level.isEmpty() && depth < DEPTH_CAP) {
            Set<Id> nextLevel = new Set<Id>();
            for (Account p : [SELECT Id, ParentId, Name FROM Account
                              WHERE Id IN :level]) {
                parentOf.put(p.Id, p.ParentId);
                if (!nameOf.containsKey(p.Id)) {
                    nameOf.put(p.Id, p.Name);
                }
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
        // SCRUM-538 ADR-5: the walk carries the company chain for the
        // rejection message.
        for (Account a : newAccounts) {
            if (!proposed.containsKey(a.Id) || a.ParentId == null) {
                continue;
            }
            List<String> chain = new List<String>{ a.Name };
            Id cur = a.ParentId;
            Set<Id> walked = new Set<Id>();
            while (cur != null) {
                if (cur == a.Id) {
                    chain.add(a.Name); // close the loop: … → X → A
                    a.addError(buildCycleMessage(chain, a.Name));
                    break;
                }
                if (!walked.add(cur)) {
                    break; // legacy cycle elsewhere: stop, no error here
                }
                chain.add(nameOf.containsKey(cur) ? nameOf.get(cur) : '');
                if (proposed.containsKey(cur)) {
                    cur = proposed.get(cur);
                } else {
                    cur = parentOf.containsKey(cur) ? parentOf.get(cur) : null;
                }
            }
        }
    }

    /**
     * SCRUM-538 ADR-5: 'Zyklus in der Firmenhierarchie: A → B → C — eine
     * Firma darf nicht eigene Vorfahr sein (C).' within 255 characters.
     * A chain that does not fit keeps the LAST names with a leading '…';
     * the hard left(255) is the last resort so the addError can never
     * exceed the house limit.
     */
    private static String buildCycleMessage(List<String> chain,
                                            String accountName) {
        String prefix = 'Zyklus in der Firmenhierarchie: ';
        String suffix =
            ' — eine Firma darf nicht eigene Vorfahr sein ('
            + accountName + ').';
        String msg = prefix + String.join(chain, ' → ') + suffix;
        if (msg.length() <= MSG_LIMIT) {
            return msg;
        }
        Integer budget = MSG_LIMIT - prefix.length() - suffix.length() - 1;
        // Backward budget pass records where the fitting tail STARTS; the
        // tail list itself is then built FORWARD (Apex List has NO
        // reverse() and add(0, n) on a bare list throws ListException —
        // both measured: deploy 0AfWU00000e2p0z0AA / run 707WU00001bLPSk).
        Integer len = 0;
        Integer tailStart = chain.size();
        for (Integer i = chain.size() - 1; i >= 0; i--) {
            String n = chain.get(i);
            Integer add = (len == 0 ? n.length() : n.length() + 3); // ' → '
            if (budget - len < add) {
                break;
            }
            len += add;
            tailStart = i;
        }
        List<String> tail = new List<String>();
        for (Integer i = tailStart; i < chain.size(); i++) {
            tail.add(chain.get(i));
        }
        msg = prefix + '…' + String.join(tail, ' → ') + suffix;
        return msg.length() > MSG_LIMIT ? msg.left(MSG_LIMIT) : msg;
    }
}