/**
 * [SCRUM-507] AC8 / F1 — recalculate ONE statement in SYSTEM context.
 *
 * WHY A BATCH: CommissionStatementService is `without sharing`, which bypasses
 * record sharing but NOT object CRUD (house fact SCRUM-505/459, measured: DML
 * runs in the acting user's CRUD/FLS mode). SCRUM507_CommissionSalesOps grants
 * Read but NOT Edit on statements — exactly per the PO spec — so a synchronous
 * recalculation triggered by a SalesOps user dies on the upsert/delete/insert
 * inside calculate(). Asynchronous Apex runs in SYSTEM context, so enqueuing a
 * batch keeps the PO spec intact AND makes AC8 work.
 *
 * The controller already ran the synchronous Permission-Set gate and the
 * Draft/lock checks for fast, clear feedback (NO_ACCESS / NOT_FOUND / LOCKED).
 * This batch RE-CHECKS the status before recalculating, because the statement
 * could have been approved in between (race); CommissionStatementService.
 * regenerate() then throws CommissionStatementException, which is caught and
 * skipped. The approval lock trigger is the backstop — nothing is corrupted.
 *
 * Single-statement variant of CommissionStatementRebuilder (SCRUM-504 house
 * template).
 *
 * @author developer-agent
 * @date 2026-12-06
 */
public without sharing class CommissionStatementRecalcBatch implements Database.Batchable<SObject>, Database.Stateful {
  private final Id statementId;

  public CommissionStatementRecalcBatch(Id statementId) {
    this.statementId = statementId;
  }

  public Database.QueryLocator start(Database.BatchableContext ctx) {
    Id id = statementId;
    return Database.getQueryLocator(
      'SELECT Id, Status__c FROM Commission_Statement__c WHERE Id = :id'
    );
  }

  public void execute(Database.BatchableContext ctx, List<Commission_Statement__c> scope) {
    for (Commission_Statement__c s : scope) {
      try {
        // regenerate() re-checks NOT_FOUND / LOCKED and then recalculates; in
        // system context the object-CRUD wall that killed the sync path is gone.
        CommissionStatementService.regenerate(s.Id);
      } catch (CommissionStatementService.CommissionStatementException e) {
        // Approved between enqueue and run -> skip. The lock trigger is the
        // backstop; a skipped recalculation leaves the approved statement alone.
        System.debug(
          'SCRUM-507 recalc skipped for ' + s.Id + ': ' + e.getMessage()
        );
      }
    }
  }

  public void finish(Database.BatchableContext ctx) {
  }
}