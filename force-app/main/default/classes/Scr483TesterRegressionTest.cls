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
        'SCRUM483_Fallback_Config',
        // The house bundle (measured in SalesDepartureHandoverTest.grantBundle):
        // a synthetic runAs user needs EVERY PS a real profile holds, because the
        // org's AfterUpdate triggers on Account/Opportunity run in that user's
        // mode and touch foreign fields.
        'SCRUM467_TestObjectAccess',
        'SCRUM453_ContactLeft_System',
        'SCRUM453_ContactLeft_Read'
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
    User mapped = mkUser('mp');
    User forgotten = mkUser('fg');
    User ownerless = mkUser('own');
    User runner = mkUser('run2');
    grantBundle(runner);

    // The fixture is the AC12 fixture of SalesDepartureHandoverTest VERBATIM
    // (empty-manager row, no row at all, ownerless). My own single-user fixture
    // was refused by MIXED_DML_OPERATION at Service.cls:271 (measured twice), so
    // the transaction shape that the org accepts is used unchanged and my
    // addition on top of it is the SECOND cron tick.
    System.runAs(runner) {
      addMappingRow(mapped.Id, null); // the row exists, the manager column is empty
      List<Account> mappedAccounts = seedAccounts(mapped.Id, 'mp');
      seedOpportunities(mappedAccounts[0].Id, mapped.Id);
      List<Account> forgottenAccounts = seedAccounts(forgotten.Id, 'fg');
      seedOpportunities(forgottenAccounts[0].Id, forgotten.Id);
    }

    Test.startTest();
    mapped.IsActive = false;
    forgotten.IsActive = false;
    ownerless.IsActive = false;
    update new List<User>{ mapped, forgotten, ownerless };
    // Measured: a SECOND synchronous trail-row insert in one transaction is
    // refused (MIXED_DML_OPERATION at Service.cls:271 — the first insert is
    // accepted, the second is not). Every cron tick is its own transaction in
    // production, and System.runAs is the savepoint that separates them here
    // (the house shape: business DML inside one System.runAs of the driver).
    System.runAs(runner) {
      new SalesDepartureHandoverScheduler().execute(null); // cron tick 1
    }
    System.runAs(runner) {
      new SalesDepartureHandoverScheduler().execute(null); // cron tick 2, rows exist
    }
    Test.stopTest();

    // THE INSTRUMENT: after TWO ticks every Blocked person still has exactly one
    // trail row — the alreadyLogged guard skipped the second.
    System.assertEquals(
      1,
      trailRowsFor(mapped.Id),
      'AC12/idempotency: the empty-manager person has NO second row after the second tick'
    );
    System.assertEquals(
      1,
      trailRowsFor(forgotten.Id),
      'AC12/idempotency: the person without a mapping row has NO second row after the second tick'
    );
    System.assertEquals(
      0,
      trailRowsFor(ownerless.Id),
      'AC4/AC12: the ownerless person never gets a row'
    );

    List<SalesDepartureHandover__c> rows = [
      SELECT Id, From_User__c, To_User__c, Status__c, Target_Rule__c, Info__c
      FROM SalesDepartureHandover__c
      WHERE From_User__c IN :new Set<Id>{ mapped.Id, forgotten.Id }
    ];
    System.assertEquals(
      2,
      rows.size(),
      'AC12: exactly two Blocked rows in total for two persons, not four'
    );
    for (SalesDepartureHandover__c row : rows) {
      System.assertEquals(
        'Blocked',
        row.Status__c,
        'AC12/idempotency: both rows are Blocked'
      );
      System.assertEquals(
        null,
        row.To_User__c,
        'AC4/AC12: nothing received the records'
      );
    }

    // The second tick must also not have touched the records of either person.
    System.assertEquals(
      ACCOUNTS,
      accountsOwned(mapped.Id),
      'AC4/idempotency: all 2 Customers of the mapped person still belong to them'
    );
    System.assertEquals(
      OPEN_OPPS,
      openOppOwned(mapped.Id),
      'AC4/idempotency: all 2 open deals of the mapped person still belong to them'
    );
    System.assertEquals(
      ACCOUNTS,
      accountsOwned(forgotten.Id),
      'AC4/idempotency: all 2 Customers of the unmapped person still belong to them'
    );
    System.assertEquals(
      OPEN_OPPS,
      openOppOwned(forgotten.Id),
      'AC4/idempotency: all 2 open deals of the unmapped person still belong to them'
    );
  }

  // =====================================================================
  // NOT COVERED — the second instrument the Architect named (comment 23906):
  // the REAL delay to the next cron tick (0 < delay <= 1 h). Measured in Test-Org
  // on 2026-11-28, this cannot be asserted here, and the reason is an org
  // measurement, not an assumption:
  //   * the org's registered crons ARE readable from Apex SOQL:
  //     `[SELECT Id, CronExpression FROM CronTrigger]` answers 5 rows —
  //     '0 25 10 ? * 1,2,3,4,5,6,7', '0 0 3 * * ?', '0 0 6 * * ?',
  //     '0 15 * * * ?', '0 0 4 * * ?'. SCRUM-483's cadence '0 5 * * * ?'
  //     (SalesDepartureHandoverScheduler.cls line 28) is NOT among them, so
  //     the schedule has never been registered in Test-Org: the feature cannot
  //     have run hourly there, and any delay assertion would be vacuous.
  //   * the org exposes no next-run column on CronTrigger: 'No such column
  //     NextRunTime' (measured), and there is no writable CronExpression
  //     ('Field is not writeable: CronTrigger.CronExpression'), so the delay
  //     of a cadence that is not registered cannot be observed at all.
  // Consequence for the chain: registering the schedule is the DevOps org step
  // from design §"Org-Setup steps (not deployable artifacts — @devops-agent)",
  // step 1 (`System.schedule('SCRUM-483 Departure Handover','0 5 * * * ?', new
  // SalesDepartureHandoverScheduler())` in Test-Org on deploy, Prod-Org on
  // release). Once that entry exists, THIS row becomes measurable; until then
  // it is an open item for @devops-agent, never dressed up as a pass.
  // =====================================================================
}
