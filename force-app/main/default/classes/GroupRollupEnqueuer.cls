/**
 * [SCRUM-521] GroupRollupEnqueuer — trigger-side enqueue logic for BOTH
 * new triggers (Account + Opportunity). One definition of "what enqueues a
 * recalc", no drift between the two trigger files.
 *
 * Account events (design ADR-3):
 *  - after insert:  ParentId != null -> enqueue the account (the job walks
 *                   up to the root and recomputes that subtree)
 *  - after update:  ParentId changed -> enqueue account + OLD parent
 *                   (the moved account lands in the new root's subtree;
 *                   the old root's subtree loses it — both recompute)
 *  - after delete / undelete: old ParentId != null -> enqueue old parent
 *  - Merge compensation (design Rev 2 §3): a merge deletes the detail
 *                   account and reparents its child accounts + opportunities
 *                   to the master WITHOUT firing triggers on the reparented
 *                   records. Measured in Test-Org (probe 2026-12-10):
 *                   reparented children carry MasterRecordId = NULL and
 *                   Opportunity has NO MasterRecordId field at all (describe:
 *                   0 hits) — the reparented records cannot reveal the
 *                   master. The deleted DETAIL record carries
 *                   MasterRecordId = master at delete time, so after delete
 *                   enqueues it directly.
 *  - Cascade/orphan deletes need no special case: a cascaded child delete
 *                   fires after delete itself; an orphaning update fires
 *                   after update with a ParentId change.
 * Opportunity events:
 *  - insert/delete/undelete: AccountId != null -> enqueue AccountId
 *  - update: AccountId, Amount, CloseDate or StageName changed -> enqueue
 *            OLD and NEW AccountId (a deal moving between accounts changes
 *            both groups; StageName drives IsWon/IsClosed)
 *
 * Recursion guard (design: "statisches hasFired-Flag wie
 * AccountLockClearHandler"): the rollup service writes ONLY rollup fields,
 * so its DML re-fires the Account trigger with an unchanged ParentId and
 * enqueues nothing; the service additionally runs async (Queueable/Batch),
 * i.e. in a different transaction. The static flag therefore guards only
 * the Account after-update path — the one path rollup DML could ever
 * re-enter. It is deliberately NOT global: a merge runs delete + update
 * in one transaction and both must enqueue (a global flag would drop the
 * second and leave a stale root).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public with sharing class GroupRollupEnqueuer {

    /** Belt-and-braces against rollup-DML re-entry (see class comment). */
    @TestVisible
    private static Boolean hasFired = false;

    // ---- Account ----------------------------------------------------------

    public static void afterInsertAccounts(List<Account> newAccounts) {
        Set<Id> ids = new Set<Id>();
        for (Account a : newAccounts) {
            if (a.ParentId != null) {
                ids.add(a.Id);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUpdateAccounts(List<Account> newAccounts,
                                           Map<Id, Account> oldMap) {
        if (hasFired) {
            return;
        }
        hasFired = true;
        Set<Id> ids = new Set<Id>();
        for (Account a : newAccounts) {
            Account old = oldMap.get(a.Id);
            if (old != null && old.ParentId != a.ParentId) {
                ids.add(a.Id);
                if (old.ParentId != null) {
                    ids.add(old.ParentId);
                }
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterDeleteAccounts(List<Account> oldAccounts) {
        Set<Id> ids = new Set<Id>();
        for (Account a : oldAccounts) {
            if (a.ParentId != null) {
                ids.add(a.ParentId);
            }
            if (a.MasterRecordId != null) {
                ids.add(a.MasterRecordId); // merge: the master's subtree grew
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUndeleteAccounts(List<Account> reactivated) {
        Set<Id> ids = new Set<Id>();
        for (Account a : reactivated) {
            if (a.ParentId != null) {
                ids.add(a.ParentId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    // ---- Opportunity ------------------------------------------------------

    public static void afterInsertOpps(List<Opportunity> newOpps) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : newOpps) {
            if (o.AccountId != null) {
                ids.add(o.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUpdateOpps(List<Opportunity> newOpps,
                                       Map<Id, Opportunity> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : newOpps) {
            Opportunity old = oldMap.get(o.Id);
            if (old == null) {
                continue;
            }
            Boolean relevant = old.AccountId != o.AccountId
                || old.Amount != o.Amount
                || old.CloseDate != o.CloseDate
                || old.StageName != o.StageName;
            if (relevant) {
                if (o.AccountId != null) {
                    ids.add(o.AccountId);
                }
                if (old.AccountId != null) {
                    ids.add(old.AccountId);
                }
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterDeleteOpps(List<Opportunity> oldOpps) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : oldOpps) {
            if (o.AccountId != null) {
                ids.add(o.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUndeleteOpps(List<Opportunity> revived) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : revived) {
            if (o.AccountId != null) {
                ids.add(o.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }
}