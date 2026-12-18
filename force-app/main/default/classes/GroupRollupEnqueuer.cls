/**
 * [SCRUM-521 + SCRUM-538] GroupRollupEnqueuer — trigger-side enqueue logic
 * for ALL triggers feeding the group rollup (Account + Opportunity +
 * SCRUM-538 Case). One definition of "what enqueues a recalc", no drift
 * between the trigger files.
 *
 * Account events (design 521 ADR-3):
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
 *  - SCRUM-538 ADR-8: the after-delete path ALSO enqueues the accounts the
 *                   deleted accounts' CASES point at (one SOQL, SYSTEM_MODE)
 *                   — a merge reparents cases without firing the Case
 *                   trigger, so the groups' open-case figures would go
 *                   stale without this compensation.
 *  - Cascade/orphan deletes need no special case: a cascaded child delete
 *                   fires after delete itself; an orphaning update fires
 *                   after update with a ParentId change.
 * Opportunity events:
 *  - insert/delete/undelete: AccountId != null -> enqueue AccountId
 *  - update: AccountId, Amount, CloseDate or StageName changed -> enqueue
 *            OLD and NEW AccountId (a deal moving between accounts changes
 *            both groups; StageName drives IsWon/IsClosed)
 * Case events (SCRUM-538 ADR-6, GroupCaseRollupTrigger):
 *  - insert/delete/undelete: AccountId != null -> enqueue AccountId
 *  - update: AccountId OR Status changed (open/close) -> enqueue OLD and
 *            NEW AccountId (a case moving between accounts changes both
 *            groups; Status drives IsClosed)
 *  - Case.AccountId == null is SKIPPED on every path: no account, no
 *            group — documented here so it is not a silent hole.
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
 * @date 2026-12-18 (SCRUM-538 case paths + delete compensation)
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
        Set<Id> deletedIds = new Set<Id>();
        for (Account a : oldAccounts) {
            deletedIds.add(a.Id);
            if (a.ParentId != null) {
                ids.add(a.ParentId);
            }
            if (a.MasterRecordId != null) {
                ids.add(a.MasterRecordId); // merge: the master's subtree grew
            }
        }
        // SCRUM-538 ADR-8: cases of the deleted accounts — their groups'
        // open-case figures must recompute too. ONE SOQL (no loop),
        // SYSTEM_MODE per house rule for every rollup query path.
        if (!deletedIds.isEmpty()) {
            for (Case c : [SELECT AccountId FROM Case
                           WHERE AccountId IN :deletedIds
                           WITH SYSTEM_MODE]) {
                if (c.AccountId != null) {
                    ids.add(c.AccountId);
                }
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

    // ---- Case (SCRUM-538 ADR-6) --------------------------------------------

    public static void afterInsertCases(List<Case> newCases) {
        Set<Id> ids = new Set<Id>();
        for (Case c : newCases) {
            if (c.AccountId != null) {
                ids.add(c.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUpdateCases(List<Case> newCases,
                                        Map<Id, Case> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Case c : newCases) {
            Case old = oldMap.get(c.Id);
            if (old == null) {
                continue;
            }
            // Relevanz wie im Haus-Muster CaseOpenCountTrigger (SCRUM-365):
            // Umhängen (AccountId) oder Status-Wechsel (öffnen/schliessen)
            // — dann ALT und NEU, damit beide Gruppen stimmen.
            Boolean relevant = old.AccountId != c.AccountId
                || old.Status != c.Status;
            if (relevant) {
                if (c.AccountId != null) {
                    ids.add(c.AccountId);
                }
                if (old.AccountId != null) {
                    ids.add(old.AccountId);
                }
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterDeleteCases(List<Case> oldCases) {
        Set<Id> ids = new Set<Id>();
        for (Case c : oldCases) {
            if (c.AccountId != null) {
                ids.add(c.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }

    public static void afterUndeleteCases(List<Case> revived) {
        Set<Id> ids = new Set<Id>();
        for (Case c : revived) {
            if (c.AccountId != null) {
                ids.add(c.AccountId);
            }
        }
        GroupRollupJob.enqueue(ids);
    }
}