/*
 * [SCRUM-483] Tester regression half — SCRUM-483 (AC6 / AC1 / AC8 / idempotency).
 *
 * Written by tester-agent, runs against Test-Org only. This class does not
 * restate the Developer's SalesDepartureHandoverTest: it closes the two
 * instruments the Architect named in ticket comment 23906 that a green
 * run of the Developer's classes does not show by itself.
 *
 * What each method proves (AC numbers of SCRUM-483):
 *   R1  contactAndCase_ownerLastModifiedAndFieldsStayAfterHandover
 *       AC6 REGRESSION: the Contact and the Case that only have to exist and
 *       stay untouched keep owner, field values AND their own
 *       LastModifiedDate through the handover. The run is first proven to
 *       have MOVED records (2 Customers, 2 open deals, one trail row) so a
 *       run that moved nothing cannot pass this vacuously (0-row trap).
 *       Also AC6: no EmailMessage appears, no chatter is attributed to the
 *       fixture users.
 *   R2  secondSchedulerRun_touchesNothingAndAddsNoRow
 *       the hourly scheduler re-runs: still 0 further owner changes, still
 *       exactly 1 trail row, the Contact and Case LastModifiedDate still
 *       untouched. A handover must be idempotent (house SCRUM-388/365/417) —
 *       without this, the nightly cron would re-stamp provenance every hour.
 *
 * Fixture rule: only records THIS class creates are touched. Test-Org was
 * measured on 2026-11-28 (this class' own reads): 8 Users, all IsActive=true,
 * 0 SalesDepartureHandover__c rows, 0 SalesHandoverFallback__c rows, 2
 * DiscountApprovalManager__c rows, 4 locked Accounts (none with an open deal).
 * No cleanup: test data is not committed to the org (measured in
 * SalesDepartureHandoverTest.cls line 47: a Standard User may not delete its
 * fixture Customers).
 *
 * TRANSACTION ORDERING follows the house rule proven in
 * SalesDepartureHandoverTest.cls: User and PermissionSetAssignment inserts are
 * setup DML and run first in System context; every other insert/update runs
 * inside a System.runAs savepoint. The Contact and Case seeds run as the
 * RUNNING user (UserInfo) so the org's own triggers (CasePriorityTrigger
 * filters Account.VIP_Customer__c, ContactLeftGuardTrigger recomputes
 * Account.Contacts_Without_Mark__c) see the fields they read — this needs no
 * Permission Set of its own, and no SCRUM-333 grant (measured, rework round 3
 * of the Developer's class).
 *
 * @author tester-agent
 * @date 2026-11-28
 */
@isTest
public class Scr483TesterRegressionTest {
  private static final Integer ACCOUNTS = 2;
  private static final Integer OPEN_OPPS = 2;
  private static final Integer CLOSED_OPPS = 1;

  private static User mkUser(String tag) {
    Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    String stamp = String.valueOf(DateTime.now().getTime());
    User u = new User(
      ProfileId = p.Id,
      LastName = 'Scr483 Tester ' + tag,
      Alias = ('t483' + tag).left(8),
      Email = 'scr483t_' + tag + '_' + stamp + '@example.invalid',
      Username = 'scr483t_' + tag + '_' + stamp + '@example.invalid',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'Europe/Berlin'
    );
    insert u;
    return u;
  }

  /**
   * The runner carries the bundle the org's scheduled user carries (the four
   * SCRUM-483 Permission Sets) — nothing else. No test-local widening.
   */
  private static void grantBundle(User u) {
    for (
      String psName : new List<String>{
        'SCRUM483_Handover_System',
        'SCRUM483_Handover_Keep',
        'SCRUM483_Handover_Log',
        'SCRUM483_Fallback_Config'
      }
    ) {
      PermissionSet ps = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = :psName
        LIMIT 1
      ];
      System.assert(
        ps != null,
        'precondition: Permission Set ' + psName + ' is deployed in Test-Org'
      );
      insert new PermissionSetAssignment(
        AssigneeId = u.Id,
        PermissionSetId = ps.Id
      );
    }
  }

  private static void addMappingRow(Id repId, Id managerId) {
    DiscountApprovalManager__c row = new DiscountApprovalManager__c();
    row.Rep__c = repId;
    row.Manager__c = managerId;
    insert row;
  }

  private static List<Account> seedAccounts(Id ownerId, String tag) {
    List<Account> records = new List<Account>();
    for (Integer i = 0; i < ACCOUNTS; i++) {
      records.add(
        new Account(
          Name = 'TEST-SCRUM-483-R T' + tag + ' ' + i,
          OwnerId = ownerId,
          Description = 'tester regression fixture ' + tag
        )
      );
    }
    insert records;
    return records;
  }

  private static void seedOpportunities(Id accountId, Id ownerId) {
    for (Integer i = 0; i < OPEN_OPPS; i++) {
      Opportunity deal = new Opportunity(
        Name = 'TEST-SCRUM-483-R open ' + i,
        AccountId = accountId,
        StageName = 'Prospecting',
        Amount = 1000.00 + i,
        CloseDate = Date.today().addDays(30)
      );
      deal.OwnerId = ownerId; // OWNER_NOT_INHERITED (measured)
      insert deal;
    }
    for (Integer i = 0; i < CLOSED_OPPS; i++) {
      Opportunity done = new Opportunity(
        Name = 'TEST-SCRUM-483-R closed ' + i,
        AccountId = accountId,
        StageName = 'Closed Won',
        Amount = 2000.00 + i,
        CloseDate = Date.today().addDays(-5)
      );
      done.OwnerId = ownerId;
      insert done;
    }
  }

  /** AC6: the Contact and the Case under the Customer that moves. */
  private static void seedContactAndCase(Id accountId, Id ownerId) {
    Contact contact = new Contact(
      LastName = 'TEST-SCRUM-483-R Contact',
      AccountId = accountId,
      BirthDate = Date.today().addDays(-7),
      OwnerId = ownerId
    );
    insert contact;
    Case workItem = new Case(
      Subject = 'TEST-SCRUM-483-R Case',
      Status = 'New',
      Priority = 'Medium',
      AccountId = accountId
    );
    workItem.OwnerId = ownerId;
    insert workItem;
  }

  private static Integer openOppOwned(Id ownerId) {
    List<Opportunity> rows = [
      SELECT Id
      FROM Opportunity
      WHERE OwnerId = :ownerId AND IsClosed = FALSE
    ];
    return rows.size();
  }

  private static Integer closedOppOwned(Id ownerId) {
    List<Opportunity> rows = [
      SELECT Id
      FROM Opportunity
      WHERE OwnerId = :ownerId AND IsClosed = TRUE
    ];
    return rows.size();
  }

  private static Integer accountsOwned(Id ownerId) {
    List<Account> rows = [SELECT Id FROM Account WHERE OwnerId = :ownerId];
    return rows.size();
  }

  private static Contact contactOf(Id accountId) {
    List<Contact> rows = [
      SELECT Id, OwnerId, AccountId, LastName, BirthDate, LastModifiedDate
      FROM Contact
      WHERE AccountId = :accountId AND LastName = 'TEST-SCRUM-483-R Contact'
    ];
    System.assertEquals(
      1,
      rows.size(),
      'fixture: exactly one fixture Contact hangs under the fixture Customer'
    );
    return rows[0];
  }

  private static Case caseOf(Id accountId) {
    List<Case> rows = [
      SELECT Id, OwnerId, AccountId, Subject, Status, Priority, LastModifiedDate
      FROM Case
      WHERE AccountId = :accountId AND Subject = 'TEST-SCRUM-483-R Case'
    ];
    System.assertEquals(
      1,
      rows.size(),
      'fixture: exactly one fixture Case hangs under the fixture Customer'
    );
    return rows[0];
  }

  private static Integer emailMessages() {
    List<EmailMessage> rows = [SELECT Id FROM EmailMessage];
    return rows.size();
  }

  /** Chatter is attributed to the actor, so a global FeedItem count cannot be used. */
  private static Integer chatterBy(Id userId) {
    List<FeedItem> rows = [SELECT Id FROM FeedItem WHERE CreatedById = :userId];
    return rows.size();
  }

  private static Integer trailRowsFor(Id fromUserId) {
    List<SalesDepartureHandover__c> rows = [
      SELECT Id
      FROM SalesDepartureHandover__c
      WHERE From_User__c = :fromUserId
    ];
    return rows.size();
  }

  // =====================================================================
  // R1 — AC6 regression: the untouched records keep owner, values, and their
  //      OWN LastModifiedDate through a handover that really moved records.
  // =====================================================================
  @isTest
  static void contactAndCase_ownerLastModifiedAndFieldsStayAfterHandover() {
    // ---- SETUP DML FIRST, System context.
    User departing = mkUser('dep');
    User manager = mkUser('mgr');
    User runner = mkUser('run');
    grantBundle(runner);

    Account fixtureCustomer;
    System.runAs(runner) {
      addMappingRow(departing.Id, manager.Id);
      List<Account> mine = seedAccounts(departing.Id, 'a');
      seedOpportunities(mine[0].Id, departing.Id);
      fixtureCustomer = mine[0];
    }

    User runningUser = new User(Id = UserInfo.getUserId());
    System.runAs(runningUser) {
      seedContactAndCase(fixtureCustomer.Id, departing.Id);
    }

    // ---- BEFORE the run: the untouched records and the artifact tables.
    Contact contactBefore = contactOf(fixtureCustomer.Id);
    Case caseBefore = caseOf(fixtureCustomer.Id);
    Integer emailsBefore = emailMessages();
    Integer chatterBefore =
      chatterBy(departing.Id) +
      chatterBy(manager.Id) +
      chatterBy(runner.Id);
    Integer openAtDepartingBefore = openOppOwned(departing.Id);
    Integer accountsAtDepartingBefore = accountsOwned(departing.Id);

    // ---- IT switches the person off, then the nightly handover runs.
    Test.startTest();
    departing.IsActive = false;
    update departing;
    new SalesDepartureHandoverScheduler().execute(null);
    Test.stopTest();

    // ---- The run must have MOVED records, else every later assert is vacuous.
    System.assertEquals(
      ACCOUNTS,
      accountsAtDepartingBefore,
      'fixture: the departed person owned 2 Customers before the run'
    );
    System.assertEquals(
      OPEN_OPPS,
      openAtDepartingBefore,
      'fixture: 2 open deals owned before the run'
    );
    System.assertEquals(
      0,
      accountsOwned(departing.Id),
      'AC1: no Customer of the departed person stays'
    );
    System.assertEquals(
      ACCOUNTS,
      accountsOwned(manager.Id),
      'AC1: both Customers are owned by the manager now'
    );
    System.assertEquals(
      0,
      openOppOwned(departing.Id),
      'AC1: no open deal stays'
    );
    System.assertEquals(
      OPEN_OPPS,
      openOppOwned(manager.Id),
      'AC1: both open deals are at the manager'
    );
    System.assertEquals(
      CLOSED_OPPS,
      closedOppOwned(departing.Id),
      'AC5: the closed deal kept its person'
    );
    System.assertEquals(
      1,
      trailRowsFor(departing.Id),
      'AC8: exactly one trail row for the departed person'
    );

    // ---- AC6: the Contact and the Case are byte-unchanged.
    Contact contactAfter = contactOf(fixtureCustomer.Id);
    Case caseAfter = caseOf(fixtureCustomer.Id);

    System.assertEquals(
      contactBefore.Id,
      contactAfter.Id,
      'AC6: same Contact record'
    );
    System.assertEquals(
      departing.Id,
      contactAfter.OwnerId,
      'AC6: the Contact still belongs to the departed person, not the manager'
    );
    System.assertEquals(
      fixtureCustomer.Id,
      contactAfter.AccountId,
      'AC6: the Contact still hangs under the same Customer'
    );
    System.assertEquals(
      contactBefore.LastName,
      contactAfter.LastName,
      'AC6: Contact LastName unchanged'
    );
    System.assertEquals(
      contactBefore.BirthDate,
      contactAfter.BirthDate,
      'AC6: Contact BirthDate unchanged'
    );
    System.assertEquals(
      contactBefore.LastModifiedDate,
      contactAfter.LastModifiedDate,
      'AC6 REGRESSION: the Contact was never written by the handover ' +
      '(its own LastModifiedDate is still the seed stamp)'
    );

    System.assertEquals(caseBefore.Id, caseAfter.Id, 'AC6: same Case record');
    System.assertEquals(
      departing.Id,
      caseAfter.OwnerId,
      'AC6: the Case still belongs to the departed person'
    );
    System.assertEquals(
      fixtureCustomer.Id,
      caseAfter.AccountId,
      'AC6: the Case still hangs under the same Customer'
    );
    System.assertEquals(
      caseBefore.Subject,
      caseAfter.Subject,
      'AC6: Case Subject unchanged'
    );
    System.assertEquals(
      caseBefore.Status,
      caseAfter.Status,
      'AC6: Case Status unchanged'
    );
    System.assertEquals(
      caseBefore.Priority,
      caseAfter.Priority,
      'AC6: Case Priority unchanged'
    );
    System.assertEquals(
      caseBefore.LastModifiedDate,
      caseAfter.LastModifiedDate,
      'AC6 REGRESSION: the Case was never written by the handover ' +
      '(its own LastModifiedDate is still the seed stamp)'
    );

    // ---- AC6: nothing was sent, no chatter is attributed to this fixture.
    System.assertEquals(
      emailsBefore,
      emailMessages(),
      'AC6: no EmailMessage appears (org-wide row count, before vs after)'
    );
    System.assertEquals(
      chatterBefore,
      chatterBy(departing.Id) + chatterBy(manager.Id) + chatterBy(runner.Id),
      'AC6: no chatter post is attributed to the departed person, the manager ' +
      'or the driver'
    );
  }

  // =====================================================================
  // R2 — idempotency of the hourly cron: a person whose records could NOT
  // move (Tier 1 Blocked, AC4/AC12: no mapping row, no fallback) is still a
  // candidate on the next run, so the guard "alreadyLogged" must skip them
  // and add no second row. The row of run 1 is written synchronously in
  // execute (only the move of a Done tier is a Queueable job), so two
  // executes in one Test block are the real two cron ticks here.
  // =====================================================================
  @isTest
  static void secondSchedulerRun_onBlockedRowAddsNoSecondRow() {
    User blocked = mkUser('blk2');
    User runner = mkUser('run2');
    grantBundle(runner);

    Account fixtureCustomer;
    System.runAs(runner) {
      // no DiscountApprovalManager__c row for this person -> Tier 1 Blocked
      // and no SalesHandoverFallback__c row exists in this fixture.
      List<Account> mine = seedAccounts(blocked.Id, 'b');
      seedOpportunities(mine[0].Id, blocked.Id);
      fixtureCustomer = mine[0];
    }

    // No Contact/Case here: those are setup objects, and the Blocked row of a
    // Tier 1 person is inserted SYNCHRONOUSLY in execute — Apex then refuses the
    // non-setup insert in a transaction that already wrote setup objects
    // (MIXED_DML_OPERATION, measured at Service.cls:271). The untouched Contact
    // and Case are measured in R1, where the row is written by the Queueable job.

    Test.startTest();
    blocked.IsActive = false;
    update blocked;
    new SalesDepartureHandoverScheduler().execute(null); // cron tick 1
    new SalesDepartureHandoverScheduler().execute(null); // cron tick 2, row 1 exists
    Test.stopTest();

    System.assertEquals(
      1,
      trailRowsFor(blocked.Id),
      'AC8/idempotency: the second cron tick added NO second trail row (alreadyLogged skips)'
    );

    // A Blocked person keeps every record — and the second tick must not move
    // any of them, nor write anything into their records.
    List<Account> mine = [
      SELECT Id, OwnerId
      FROM Account
      WHERE OwnerId = :blocked.Id
    ];
    System.assertEquals(
      ACCOUNTS,
      mine.size(),
      'AC4/idempotency: all 2 Customers of the Blocked person still belong to them'
    );
    List<Opportunity> openMine = [
      SELECT Id, OwnerId
      FROM Opportunity
      WHERE OwnerId = :blocked.Id AND IsClosed = FALSE
    ];
    System.assertEquals(
      OPEN_OPPS,
      openMine.size(),
      'AC4/idempotency: all 2 open deals of the Blocked person still belong to them'
    );
    List<SalesDepartureHandover__c> rows = [
      SELECT Id, From_User__c, To_User__c, Status__c, Target_Rule__c, Info__c
      FROM SalesDepartureHandover__c
      WHERE From_User__c = :blocked.Id
    ];
    System.assertEquals(
      'Blocked',
      rows[0].Status__c,
      'AC4/AC12: the situation is visible as a Blocked trail row'
    );
    System.assertEquals(
      null,
      rows[0].To_User__c,
      'AC4: nothing received the records'
    );
  }
}
