/**
 * [SCRUM-507] Coverage for the four infrastructure classes that none of the six
 * behavioural test classes ever loads: the monthly scheduler, the rebuilder
 * batch, and the two record-page controllers.
 *
 * WHY THIS CLASS EXISTS: the CI Apex gate applies the Prod rule (75 % coverage
 * per changed class) during the check-only validate of the branch delta. Those
 * four classes sat at 0 % — not because they are untested in substance, but
 * because no test class referenced them, so the coverage report never listed
 * them at all.
 *
 * HOUSE RULE (442/467): User / PermissionSetAssignment DML strictly first, all
 * business DML afterwards under System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-06
 */
@isTest
private class SCRUM507CommissionInfraTest {
  private static final Date FEB = Date.newInstance(2026, 2, 1);
  private static final Date MAR = Date.newInstance(2026, 3, 1);

  /** Database.BatchableContext declares two methods — nothing to stub. */
  private class MockBatchContext implements Database.BatchableContext {
    public Id getJobId() {
      return null;
    }

    public Id getChildJobId() {
      return null;
    }
  }

  private class Actors {
    User engine;
    User owner;
    User manager;
    User finance;
    User salesOps;
    User outsider;
  }

  /** SETUP DML — runs strictly before any business DML. */
  private static Actors mkActors(String tag) {
    Actors a = new Actors();
    a.engine = SCRUM507CommissionFixtures.mkEngineUser(tag + 'e');
    a.manager = SCRUM507CommissionFixtures.mkUser(
      tag + 'm',
      new List<String>{ 'SCRUM507_CommissionManager' }
    );
    a.owner = SCRUM507CommissionFixtures.mkUser(
      tag + 'o',
      SCRUM507CommissionFixtures.repPs(),
      a.manager.Id
    );
    a.finance = SCRUM507CommissionFixtures.mkUser(
      tag + 'f',
      new List<String>{ 'SCRUM507_CommissionFinance' }
    );
    a.salesOps = SCRUM507CommissionFixtures.mkUser(
      tag + 's',
      new List<String>{ 'SCRUM507_CommissionSalesOps' }
    );
    // no commission Permission Set at all — the control case
    a.outsider = SCRUM507CommissionFixtures.mkUser(
      tag + 'x',
      SCRUM507CommissionFixtures.foreignPs()
    );
    return a;
  }

  /**
   * Builds a complete, calculable month for `rep` and writes its statement.
   * Runs as the engine user: CommissionStatementService is `without sharing`,
   * which bypasses record-level sharing but NOT object CRUD or FLS, so only an
   * Admin-PS user can write the rows.
   */
  private static Id mkMonth(User rep, Date month, String tag) {
    Integer year = month.year();
    Integer quarter = ((month.month() - 1) / 3) + 1;
    SCRUM507CommissionFixtures.mkTarget(rep.Id, year, quarter, 100000.00);
    SCRUM507CommissionFixtures.mkRate(
      rep.Id,
      year,
      quarter,
      CommissionStatementService.STANDARD_FAMILY,
      5.00,
      8.00
    );
    Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
      'SCRUM-507 infra ' + tag,
      50000.00,
      month.toStartOfMonth().addDays(9),
      true,
      null
    );
    SCRUM507CommissionFixtures.mkSplit(deal.Id, rep.Id, 100.00);
    List<Commission_Statement__c> written = CommissionStatementService.calculate(
      new Set<Id>{ rep.Id },
      month
    );
    System.assertEquals(1, written.size(), 'Fixture: eine Abrechnung erzeugt');
    return written[0].Id;
  }

  // ------------------------------------------------------------------ //
  //  CommissionStatementRebuilder                                      //
  // ------------------------------------------------------------------ //

  /**
   * A rep without splits earns nothing, so the batch must not run at all —
   * an empty statement in front of the manager is noise, not information.
   */
  @isTest
  static void rebuilder_runOnceWithoutSplitsReturnsNull() {
    Actors a = mkActors('rb0');

    Test.startTest();
    String batchId;
    System.runAs(a.engine) {
      batchId = CommissionStatementRebuilder.runOnce(FEB);
    }
    Test.stopTest();

    System.assertEquals(
      null,
      batchId,
      'Ohne Split ist kein Rep im Scope — kein Batch und keine leere Abrechnung'
    );
  }

  /**
   * With a split in the org the batch is queued, and because the statement is
   * upserted on Rep_Period_Key__c the second run UPDATES the row the fixture
   * already wrote instead of creating a second one (T1 / AC12 idempotency).
   */
  @isTest
  static void rebuilder_runOnceWithSplitsQueuesBatchAndStaysIdempotent() {
    Actors a = mkActors('rb1');

    Test.startTest();
    String batchId;
    System.runAs(a.engine) {
      mkMonth(a.owner, FEB, 'rb1');
      batchId = CommissionStatementRebuilder.runOnce(FEB);
    }
    Test.stopTest();

    System.assertNotEquals(
      null,
      batchId,
      'Ein Rep hat Splits — der Batch wird gestartet'
    );

    System.runAs(a.owner) {
      List<Commission_Statement__c> mine = [
        SELECT Id, Period_Month__c
        FROM Commission_Statement__c
        WHERE Rep__c = :a.owner.Id
      ];
      System.assertEquals(
        1,
        mine.size(),
        'AC12: der zweite Lauf erzeugt KEINE zweite Abrechnung'
      );
      System.assertEquals(FEB, mine[0].Period_Month__c, 'Fuer den richtigen Monat');
    }
  }

  /**
   * Exercises start/execute/finish directly, which covers BOTH locator
   * branches: the empty one (no rep has a split yet) and the real one. Also
   * covers the null-month constructor path.
   */
  @isTest
  static void rebuilder_batchMethodsCoverBothLocatorBranches() {
    Actors a = mkActors('rb2');
    MockBatchContext ctx = new MockBatchContext();

    Test.startTest();
    System.runAs(a.engine) {
      // branch 1 — nothing in scope yet, and a null month falls back to today
      CommissionStatementRebuilder empty = new CommissionStatementRebuilder(null);
      System.assertNotEquals(
        null,
        empty.start(ctx),
        'Ein leerer QueryLocator ist legal und läuft ohne Batches'
      );
      empty.finish(ctx);

      // branch 2 — a rep now has a split, so the locator names the scope
      mkMonth(a.owner, MAR, 'rb2');
      CommissionStatementRebuilder full = new CommissionStatementRebuilder(
        Date.newInstance(2026, 3, 15)
      );
      System.assertNotEquals(
        null,
        full.start(ctx),
        'Der Locator fuer den Scope ist gesetzt'
      );
      full.execute(ctx, new List<User>{ a.owner });
      full.finish(ctx);
    }
    Test.stopTest();

    System.runAs(a.owner) {
      List<Commission_Statement__c> mine = [
        SELECT Id
        FROM Commission_Statement__c
        WHERE Rep__c = :a.owner.Id
      ];
      System.assertEquals(
        1,
        mine.size(),
        'execute() hat die Abrechnung ueber den Batch-Pfad geschrieben'
      );
    }
  }

  // ------------------------------------------------------------------ //
  //  CommissionStatementScheduler                                      //
  // ------------------------------------------------------------------ //

  /**
   * The scheduler always works on the month that just ended. The context
   * argument is unused by the implementation, so null is passed rather than
   * mocking an interface the production code never reads.
   */
  @isTest
  static void scheduler_executeCalculatesTheMonthThatJustEnded() {
    Actors a = mkActors('sc1');
    Date lastMonth = Date.today().toStartOfMonth().addMonths(-1);

    Test.startTest();
    System.runAs(a.engine) {
      mkMonth(a.owner, lastMonth, 'sc1');
      new CommissionStatementScheduler().execute(null);
    }
    Test.stopTest();

    System.runAs(a.owner) {
      List<Commission_Statement__c> mine = [
        SELECT Id, Period_Month__c
        FROM Commission_Statement__c
        WHERE Rep__c = :a.owner.Id
      ];
      System.assertEquals(
        1,
        mine.size(),
        'Der Scheduler berechnet genau einen Monat'
      );
      System.assertEquals(
        lastMonth.toStartOfMonth(),
        mine[0].Period_Month__c,
        'Period_Month__c ist der abgelaufene Monat, nicht der laufende'
      );
    }
  }

  // ------------------------------------------------------------------ //
  //  CommissionApprovalController                                      //
  // ------------------------------------------------------------------ //

  /**
   * getStatement: the NOT_FOUND branch (a valid Id that is not a statement) and
   * the OK branch as the owning rep. The button flags are derived from the
   * Permission Set, so a rep holding neither set gets false for both.
   */
  @isTest
  static void approvalController_getStatementReportsMissingAndFound() {
    Actors a = mkActors('ac1');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac1');
      Map<String, Object> missing = CommissionApprovalController.getStatement(
        a.owner.Id
      );
      System.assertEquals(
        'NOT_FOUND',
        missing.get('status'),
        'Eine gueltige Id, die keine Abrechnung ist, wird als NOT_FOUND gemeldet'
      );
    }
    Test.stopTest();

    System.runAs(a.owner) {
      Map<String, Object> out = CommissionApprovalController.getStatement(
        statementId
      );
      System.assertEquals('OK', out.get('status'), 'Der Rep liest die eigene Abrechnung');
      System.assertEquals(statementId, out.get('id'), 'Die Id wird zurueckgegeben');
      System.assertEquals(
        CommissionStatementService.STATUS_DRAFT,
        out.get('statusCode'),
        'Frisch erzeugt ist draft'
      );
      System.assertEquals(true, out.get('isDraft'), 'isDraft fuer die Buttons');
      System.assertEquals(
        false,
        out.get('canApprove'),
        'Ein Rep haelt die Manager-PS nicht — keine Freigabe-Schaltflaeche'
      );
      System.assertEquals(
        false,
        out.get('canRegenerate'),
        'und auch keine Neuberechnung'
      );
    }
  }

  /** getLines returns one row per position, ordered by close date. */
  @isTest
  static void approvalController_getLinesReturnsThePositions() {
    Actors a = mkActors('ac2');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac2');
    }
    Test.stopTest();

    System.runAs(a.owner) {
      Map<String, Object> out = CommissionApprovalController.getLines(statementId);
      System.assertEquals('OK', out.get('status'), 'Die Zeilen sind lesbar');
      List<Map<String, Object>> rows = (List<Map<String, Object>>) out.get('rows');
      System.assert(!rows.isEmpty(), 'Mindestens eine Position vorhanden');
      System.assert(
        rows[0].containsKey('commissionAmount'),
        'Jede Zeile traegt den Provisionsbetrag'
      );
    }
  }

  /** AC9 — without the Manager PS the approve call is refused before any DML. */
  @isTest
  static void approvalController_approveIsRefusedWithoutManagerPermissionSet() {
    Actors a = mkActors('ac3');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac3');
    }
    Test.stopTest();

    System.runAs(a.owner) {
      Map<String, Object> out = CommissionApprovalController.approve(statementId);
      System.assertEquals('NO_ACCESS', out.get('status'), 'Ohne Manager-PS keine Freigabe');
      System.assertEquals(
        'Keine Freigabe-berechtigung.',
        out.get('message'),
        'Der Text ist der, den die Komponente zeigt'
      );
    }
  }

  /**
   * AC9 — the rep's manager approves, and the statement really flips to
   * Approved with the manager recorded as approver.
   */
  @isTest
  static void approvalController_approveByManagerLocksTheStatement() {
    Actors a = mkActors('ac4');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac4');
    }
    Test.stopTest();

    System.runAs(a.manager) {
      Map<String, Object> out = CommissionApprovalController.approve(statementId);
      System.assertEquals('OK', out.get('status'), 'AC9: der Vorgesetzte gibt frei');
    }

    System.runAs(a.owner) {
      List<Commission_Statement__c> s = [
        SELECT Id, Status__c, Approved_By__c
        FROM Commission_Statement__c
        WHERE Id = :statementId
      ];
      System.assertEquals(
        CommissionStatementService.STATUS_APPROVED,
        s[0].Status__c,
        'Der Status ist freigegeben'
      );
      System.assertEquals(
        a.manager.Id,
        s[0].Approved_By__c,
        'Freigegeben hat der Manager, nicht der Engine-Benutzer'
      );
    }
  }

  /**
   * AC9 — a second approval is refused. This also covers the ERROR branch of
   * the controller, which turns the service exception into a message.
   */
  @isTest
  static void approvalController_approveTwiceReturnsTheServiceMessage() {
    Actors a = mkActors('ac5');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac5');
    }
    Test.stopTest();

    System.runAs(a.manager) {
      Map<String, Object> first = CommissionApprovalController.approve(statementId);
      System.assertEquals('OK', first.get('status'), 'Die erste Freigabe geht');

      Map<String, Object> second = CommissionApprovalController.approve(statementId);
      System.assertEquals('ERROR', second.get('status'), 'AC9: keine doppelte Freigabe');
      System.assertEquals(
        CommissionStatementService.MSG_ALREADY_APPROVED,
        second.get('message'),
        'Die Meldung kommt aus dem Service, nicht aus dem Controller'
      );
    }
  }

  /**
   * AC8 — regenerate is Sales Operations only, and an Approved statement is
   * locked (MSG_LOCKED) before anything is enqueued. The SUCCESS path is
   * asserted separately below (F1 fix): SalesOps is Read-only on statements per
   * the PO spec, so the recalculation runs in an enqueued batch in system
   * context, not synchronously.
   */
  @isTest
  static void approvalController_regenerateIsSalesOpsOnlyAndLockedWhenApproved() {
    Actors a = mkActors('ac6');

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, FEB, 'ac6');
    }
    Test.stopTest();

    System.runAs(a.owner) {
      Map<String, Object> denied = CommissionApprovalController.regenerate(
        statementId
      );
      System.assertEquals(
        'NO_ACCESS',
        denied.get('status'),
        'Ein Rep darf nicht neu berechnen'
      );
    }

    System.runAs(a.manager) {
      CommissionApprovalController.approve(statementId);
    }

    System.runAs(a.salesOps) {
      Map<String, Object> locked = CommissionApprovalController.regenerate(
        statementId
      );
      System.assertEquals(
        'ERROR',
        locked.get('status'),
        'AC8: eine freigegebene Abrechnung laesst sich nicht neu berechnen'
      );
      System.assertEquals(
        CommissionStatementService.MSG_LOCKED,
        locked.get('message'),
        'Die Sperrmeldung aus dem Service'
      );
    }
  }

  /**
   * AC8 / F1 — the manual regenerate path, end to end in SYSTEM context.
   *
   * This is the AC8 artefact that was missing when review F1 rejected the sync
   * path. SalesOps is Read-only on statements (PO spec), so the recalculation
   * is enqueued as a batch that runs in system context. Chain proven here:
   * PS gate -> synchronous Draft check -> enqueue (QUEUED) -> batch
   * recalculates -> after stopTest() the statement total reflects the CHANGED
   * deal amount.
   */
  @isTest
  static void ac8_salesOpsRegenerateRunsInSystemContextAndUpdatesTheStatement() {
    Actors a = mkActors('ac8');
    Date month = Date.newInstance(2026, 2, 1);

    Test.startTest();
    Id statementId;
    System.runAs(a.engine) {
      statementId = mkMonth(a.owner, month, 'ac8');
    }

    // total BEFORE the deal changes (Finance has View All on statements)
    Decimal before;
    System.runAs(a.finance) {
      before = [
        SELECT Total_Commission__c
        FROM Commission_Statement__c
        WHERE Id = :statementId
      ].Total_Commission__c;
    }

    // change the deal — amount UP, so no clawback event is written and the only
    // thing that can move the total is the recalculation itself
    System.runAs(a.engine) {
      Deal_Commission_Split__c sp = [
        SELECT Opportunity__c
        FROM Deal_Commission_Split__c
        WHERE Rep__c = :a.owner.Id
        LIMIT 1
      ];
      update new Opportunity(Id = sp.Opportunity__c, Amount = 150000.00);
    }

    // SalesOps triggers the regenerate — the path that was dead before F1
    System.runAs(a.salesOps) {
      Map<String, Object> out = CommissionApprovalController.regenerate(
        statementId
      );
      System.assertEquals(
        'QUEUED',
        out.get('status'),
        'AC8: die Neuberechnung wird eingereiht, nicht synchronous ausgefuehrt'
      );
    }
    Test.stopTest();

    // the batch ran in system context; the total now reflects the changed deal
    Decimal after;
    System.runAs(a.finance) {
      after = [
        SELECT Total_Commission__c
        FROM Commission_Statement__c
        WHERE Id = :statementId
      ].Total_Commission__c;
    }
    System.assertNotEquals(
      before,
      after,
      'AC8: der Total spiegelt den geaenderten Deal — die Neuberechnung lief ' +
      'im System-Kontext, obwohl SalesOps auf der Abrechnung nur read hat'
    );
  }

  // ------------------------------------------------------------------ //
  //  CommissionFinanceOverviewController                               //
  // ------------------------------------------------------------------ //

  /**
   * AC11 — Finance gets a continuous 12-month series per team. The first month
   * of the window has no predecessor inside it, so its delta stays null.
   */
  @isTest
  static void financeOverview_returnsATwelveMonthSeriesPerTeam() {
    Actors a = mkActors('fo1');

    Test.startTest();
    System.runAs(a.engine) {
      mkMonth(a.owner, FEB, 'fo1');
    }
    Test.stopTest();

    System.runAs(a.finance) {
      Map<String, Object> out = CommissionFinanceOverviewController.getOverview();
      System.assertEquals('OK', out.get('status'), 'Finance darf die Übersicht sehen');

      List<Date> months = (List<Date>) out.get('months');
      System.assertEquals(12, months.size(), 'Ein volles 12-Monats-Fenster');

      List<Map<String, Object>> rows = (List<Map<String, Object>>) out.get('rows');
      System.assert(!rows.isEmpty(), 'Mindestens eine Team-Zeile');
      Map<String, Integer> perTeam = new Map<String, Integer>();
      for (Map<String, Object> r : rows) {
        String teamName = (String) r.get('team');
        perTeam.put(
          teamName,
          perTeam.containsKey(teamName) ? perTeam.get(teamName) + 1 : 1
        );
      }
      System.assert(!perTeam.isEmpty(), 'Mindestens ein Team ausgewiesen');
      for (String teamName : perTeam.keySet()) {
        System.assertEquals(
          12,
          perTeam.get(teamName),
          'Jedes Team bekommt die volle Monatsserie, auch leere Monate: ' +
          teamName
        );
      }
      System.assertEquals(
        null,
        rows[0].get('delta'),
        'Der erste Monat der Serie hat keinen Vorgänger — delta bleibt null'
      );
    }
  }

  /**
   * AC10 — a user with no commission Permission Set gets NO_ACCESS and an empty
   * row set rather than another team's numbers.
   */
  @isTest
  static void financeOverview_withoutPermissionSetReturnsNoAccess() {
    Actors a = mkActors('fo2');

    Test.startTest();
    System.runAs(a.outsider) {
      Map<String, Object> out = CommissionFinanceOverviewController.getOverview();
      System.assertEquals(
        'NO_ACCESS',
        out.get('status'),
        'AC10: ohne Object-Zugriff gibt es keine Zahlen'
      );
      List<Map<String, Object>> rows = (List<Map<String, Object>>) out.get('rows');
      System.assertEquals(0, rows.size(), 'und auch keine Zeilen');
    }
    Test.stopTest();
  }
}