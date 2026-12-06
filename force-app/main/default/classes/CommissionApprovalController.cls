/**
 * [SCRUM-507] CommissionApprovalController — the server side of the two record
 * page buttons (design: commissionStatementActions).
 *
 * with sharing, so record-level access follows the running user: AC10 is enforced
 * by the platform, not re-implemented here. A rep who opens a statement they do
 * not own gets NO_ACCESS rather than the data.
 *
 * approve  — only the rep's manager, only a Draft statement (AC9). The service
 *            raises CommissionStatementException with the specific message
 *            ("Bereits freigegeben" / "Kein Manager zugeordnet"); this controller
 *            turns it into {status:'ERROR', message:...} so the LWC can show it.
 * regenerate — Sales Operations only, and only while Draft (AC8).
 *
 * Both check the Permission Set server side: a button that is merely hidden in
 * the UI is not an access control.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public with sharing class CommissionApprovalController {
  private static final String PS_MANAGER = 'SCRUM507_CommissionManager';
  private static final String PS_SALES_OPS = 'SCRUM507_CommissionSalesOps';

  /**
   * Loads one statement for the record page.
   * status: OK | NO_ACCESS | NOT_FOUND
   */
  @AuraEnabled
  public static Map<String, Object> getStatement(Id statementId) {
    Map<String, Object> out = new Map<String, Object>();
    if (!Commission_Statement__c.SObjectType.getDescribe().isAccessible()) {
      out.put('status', 'NO_ACCESS');
      return out;
    }

    List<Commission_Statement__c> found = [
      SELECT
        Id,
        Name,
        Rep__c,
        Period_Month__c,
        Status__c,
        Total_Commission__c,
        Team_Name__c,
        Approved_By__c,
        Approved_Date__c,
        Rep_Period_Key__c
      FROM Commission_Statement__c
      WHERE Id = :statementId
      LIMIT 1
    ];
    if (found.isEmpty()) {
      out.put('status', 'NOT_FOUND');
      return out;
    }

    Commission_Statement__c s = found[0];
    out.put('status', 'OK');
    out.put('id', s.Id);
    out.put('name', s.Name);
    out.put('repId', s.Rep__c);
    out.put(
      'periodMonth',
      s.Period_Month__c == null ? null : String.valueOf(s.Period_Month__c)
    );
    out.put('statusCode', s.Status__c);
    out.put(
      'approved',
      s.Status__c == CommissionStatementService.STATUS_APPROVED
    );
    out.put('total', s.Total_Commission__c);
    out.put('teamName', s.Team_Name__c);
    out.put(
      'approvedByName',
      s.Approved_By__c == null ? null : s.Approved_By__c
    );
    out.put('isDraft', s.Status__c == CommissionStatementService.STATUS_DRAFT);
    out.put(
      'canApprove',
      holdsPermissionSet(PS_MANAGER) &&
      s.Status__c == CommissionStatementService.STATUS_DRAFT
    );
    out.put(
      'canRegenerate',
      holdsPermissionSet(PS_SALES_OPS) &&
      s.Status__c == CommissionStatementService.STATUS_DRAFT
    );
    return out;
  }

  /**
   * The lines of one statement, for the same record page.
   * status: OK | NO_ACCESS | NOT_FOUND
   */
  @AuraEnabled
  public static Map<String, Object> getLines(Id statementId) {
    Map<String, Object> out = new Map<String, Object>();
    if (
      !Commission_Statement_Line__c.SObjectType.getDescribe().isAccessible()
    ) {
      out.put('status', 'NO_ACCESS');
      return out;
    }

    List<Commission_Statement_Line__c> lines = [
      SELECT
        Id,
        Deal_Number__c,
        Close_Date__c,
        Product_Family__c,
        Line_Type__c,
        Share_Percent__c,
        Rate__c,
        Share_Amount__c,
        Commission_Amount__c
      FROM Commission_Statement_Line__c
      WHERE Statement__c = :statementId
      WITH SECURITY_ENFORCED
      ORDER BY Close_Date__c ASC, Id ASC
    ];

    List<Map<String, Object>> rows = new List<Map<String, Object>>();
    for (Commission_Statement_Line__c l : lines) {
      Map<String, Object> row = new Map<String, Object>();
      row.put('id', l.Id);
      row.put('dealNumber', l.Deal_Number__c);
      row.put(
        'closeDate',
        l.Close_Date__c == null ? null : String.valueOf(l.Close_Date__c)
      );
      row.put('productFamily', l.Product_Family__c);
      row.put('lineType', l.Line_Type__c);
      row.put('sharePercent', l.Share_Percent__c);
      row.put('rate', l.Rate__c);
      row.put('shareAmount', l.Share_Amount__c);
      row.put('commissionAmount', l.Commission_Amount__c);
      rows.add(row);
    }

    out.put('status', 'OK');
    out.put('rows', rows);
    return out;
  }

  /** AC9: approve. Returns {status: OK|ERROR|NO_ACCESS, message: ...}. */
  @AuraEnabled
  public static Map<String, Object> approve(Id statementId) {
    Map<String, Object> out = new Map<String, Object>();
    if (!holdsPermissionSet(PS_MANAGER)) {
      out.put('status', 'NO_ACCESS');
      out.put('message', 'Keine Freigabe-berechtigung.');
      return out;
    }
    try {
      CommissionStatementService.approve(statementId);
      out.put('status', 'OK');
      return out;
    } catch (CommissionStatementService.CommissionStatementException e) {
      out.put('status', 'ERROR');
      out.put('message', e.getMessage());
      return out;
    }
  }

  /**
   * AC8 / F1: regenerate, Sales Operations only, Draft only.
   *
   * The recalculation is NOT run synchronously here. SalesOps is Read-only on
   * statements (PO spec) and the service is `without sharing` — which bypasses
   * record sharing but NOT object CRUD — so a synchronous recalc would die on
   * DML. Instead: synchronous PS gate + Draft/lock checks for fast feedback,
   * then an enqueued batch that recalculates in SYSTEM context. The LWC shows
   * "Neuberechnung gestartet" and must not expect the new totals immediately.
   */
  @AuraEnabled
  public static Map<String, Object> regenerate(Id statementId) {
    Map<String, Object> out = new Map<String, Object>();
    if (!holdsPermissionSet(PS_SALES_OPS)) {
      out.put('status', 'NO_ACCESS');
      out.put('message', 'Keine Berechtigung zur Neuberechnung.');
      return out;
    }
    // synchronous pre-checks WITHOUT sharing, so a Read-only SalesOps user gets
    // clear feedback (NOT_FOUND / LOCKED) before the batch is enqueued
    String check = CommissionStatementService.checkRegenerate(statementId);
    if (check == 'NOT_FOUND') {
      out.put('status', 'NOT_FOUND');
      out.put('message', CommissionStatementService.MSG_NOT_FOUND);
      return out;
    }
    if (check == 'LOCKED') {
      out.put('status', 'ERROR');
      out.put('message', CommissionStatementService.MSG_LOCKED);
      return out;
    }
    Database.executeBatch(new CommissionStatementRecalcBatch(statementId), 1);
    out.put('status', 'QUEUED');
    out.put(
      'message',
      'Neuberechnung gestartet — das Ergebnis folgt, sobald der Batch läuft.'
    );
    return out;
  }

  /**
   * Does the running user hold the named Permission Set?
   * PermissionSetAssignment is queryable for the running user's own assignments;
   * a user without the set simply gets no row.
   */
  private static Boolean holdsPermissionSet(String psName) {
    for (PermissionSetAssignment p : [
      SELECT PermissionSet.Name
      FROM PermissionSetAssignment
      WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSet.Name = :psName
      LIMIT 1
    ]) {
      return true;
    }
    return false;
  }
}
