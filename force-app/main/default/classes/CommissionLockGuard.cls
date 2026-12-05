/**
 * [SCRUM-507] CommissionLockGuard — the single switch that lets the approval
 * service write to a locked (Approved) statement.
 *
 * AC9 requires the lock to hold "for every user, including an administrator",
 * which cannot be expressed through FLS — it has to be a business rule.
 * CommissionStatementLockTrigger rejects every update and delete on an Approved
 * statement or one of its lines. The approve service is the ONLY write path that
 * may pass that guard (design ADR-5), so it wraps its DML in begin()/clear().
 *
 * The flag is static and therefore per-transaction: it can never leak into
 * another request, and it is reset in a finally block so a failing approval
 * cannot leave the guard open for the rest of the transaction.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionLockGuard {

    private static Boolean bypass = false;

    /** True while the approval service is writing (trigger reads this). */
    public static Boolean isBypassed() {
        return bypass;
    }

    /** Opens the guard. Callers must pair this with clear() in a finally block. */
    public static void begin() {
        bypass = true;
    }

    /** Closes the guard again. */
    public static void clear() {
        bypass = false;
    }
}