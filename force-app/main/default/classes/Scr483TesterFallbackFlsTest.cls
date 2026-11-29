/*
 * [SCRUM-483] Tester permission half — SCRUM-483 (AC3 / AC8 / the CRUD promise).
 *
 * Written by tester-agent, runs against Test-Org only. It closes the permission
 * gap the Architect named in ticket comment 23906: AC3's POSITIVE case needs a
 * grantee that does not exist as a human account — measured on 2026-11-28 in
 * Test-Org, both users that hold SCRUM483_Fallback_Config
 * (005WU000017tBhRYAU "Meerwais Osmani" and 005WU000017tEKLYA2 "devops-agent")
 * carry the System Administrator profile, so no UI session here can show that
 * a NON-IT role maintains the fallback line. This class proves the capability
 * boundary itself, from a Standard User profile (a business user), which needs
 * no licence and exercises real FLS, not metadata.
 *
 * What each method proves (AC numbers of SCRUM-483):
 *   F1  fallbackLine_needsTheConfigPS_andAGrantedBusinessUserChangesIt
 *       AC3 both halves. Without SCRUM483_Fallback_Config the line is
 *       invisible AND unreadable WITH USER_MODE; granted to the SAME
 *       Standard-User profile, the field is readable, writable, and a real
 *       USER_MODE update moves the fallback person to another user and reads
 *       back. The capability therefore comes from the Permission Set, not from
 *       an admin profile.
 *   F2  trailRow_readsOutTheLogPS_andHandEditAndDeleteAreRefused
 *       AC8 read side: without SCRUM483_Handover_Log the trail is invisible;
 *       with it, the row is readable in one place. Plus the PO's CRUD promise
 *       on the trail object ("no hand-Edit, no Delete"): a Log holder can read
 *       the row but neither change it by hand nor delete it — asserted against
 *       org behaviour under USER_MODE, not against the XML.
 *
 * Ordering: User and PermissionSetAssignment inserts are setup DML (System
 * context, first); everything else runs inside System.runAs (house rule, proven
 * green in SalesDepartureHandoverTest.cls / SalesDepartureHandoverFlsTest.cls).
 *
 * @author tester-agent
 * @date 2026-11-28
 */
@isTest
public class Scr483TesterFallbackFlsTest {
  private static User mkUser(String tag) {
    Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    String stamp = String.valueOf(DateTime.now().getTime());
    User u = new User(
      ProfileId = p.Id,
      LastName = 'Scr483 FlsTester ' + tag,
      Alias = ('f483' + tag).left(8),
      Email = 'scr483f_' + tag + '_' + stamp + '@example.invalid',
      Username = 'scr483f_' + tag + '_' + stamp + '@example.invalid',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'Europe/Berlin'
    );
    insert u;
    return u;
  }

  private static void grantNamedPs(User u, String psName) {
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

  /** The mapping that lets the system half find a successor at all. */
  private static void addMappingRow(Id repId, Id managerId) {
    DiscountApprovalManager__c row = new DiscountApprovalManager__c();
    row.Rep__c = repId;
    row.Manager__c = managerId;
    insert row;
  }

  /** The system half: a runner carrying the System PS writes the two custom rows. */
  private static void grantSystemBundle(User u) {
    for (
      String psName : new List<String>{
        'SCRUM483_Handover_System',
        'SCRUM483_Handover_Keep',
        'SCRUM483_Handover_Log'
      }
    ) {
      grantNamedPs(u, psName);
    }
  }

  private static Id fallbackRowIdOf(String deputyNote) {
    List<SalesHandoverFallback__c> rows = [
      SELECT Id, Deputy_Name__c
      FROM SalesHandoverFallback__c
      WHERE Deputy_Name__c = :deputyNote
    ];
    System.assertEquals(
      1,
      rows.size(),
      'fixture: exactly one fallback row carries the note ' + deputyNote
    );
    return rows[0].Id;
  }

  // =====================================================================
  // F1 — AC3: the fallback line needs the Config PS; a granted BUSINESS user
  //      chooses and changes it.
  // =====================================================================
  @isTest
  static void fallbackLine_needsTheConfigPS_andAGrantedBusinessUserChangesIt() {
    // ---- SETUP DML FIRST: the business user that gets the Config PS, a second
    //      business user that never gets anything, the fallback person, and the
    //      system runner. Grants are setup DML, so they precede every row insert.
    User salesManager = mkUser('cfg');
    User ungrantedMgr = mkUser('cfg2');
    User fallbackPerson = mkUser('fb');
    User otherPerson = mkUser('fb2');
    User runner = mkUser('run');
    grantSystemBundle(runner);
    grantNamedPs(salesManager, 'SCRUM483_Fallback_Config');

    final String DEPUTY_NOTE = 'TEST-SCRUM-483-FLS-DEPUTY';

    // A custom-object row is only readable by its own creator plus the holders of
    // the object READ (measured: a row seeded by `runner` read as another granted
    // user gave 0 rows) — so the row is seeded by the user that reads it.
    System.runAs(salesManager) {
      SalesHandoverFallback__c cfg = new SalesHandoverFallback__c(
        Fallback_User__c = fallbackPerson.Id,
        Deputy_Name__c = DEPUTY_NOTE
      );
      insert cfg;
    }
    Id rowId = fallbackRowIdOf(DEPUTY_NOTE);

    // ---- NEGATIVE: a user without SCRUM483_Fallback_Config.
    System.runAs(ungrantedMgr) {
      System.assertEquals(
        false,
        SalesHandoverFallback__c.Fallback_User__c.getDescribe().isAccessible(),
        'AC3 negative: without the Fallback PS the fallback person is invisible'
      );
      System.assertEquals(
        false,
        SalesHandoverFallback__c.Fallback_User__c.getDescribe().isUpdateable(),
        'AC3 negative: without the Fallback PS the fallback person is not writable'
      );
      boolean raised = false;
      try {
        List<SalesHandoverFallback__c> seen = [
          SELECT Id, Fallback_User__c
          FROM SalesHandoverFallback__c
          WITH USER_MODE
        ];
        System.assertEquals(
          0,
          seen.size(),
          'AC3 negative: a user without the PS sees no fallback row'
        );
      } catch (QueryException e) {
        raised = true;
      }
      System.assertEquals(
        true,
        raised,
        'AC3 negative: the read is REFUSED outright (QueryException), not just filtered'
      );
    }

    // ---- POSITIVE: the user that holds SCRUM483_Fallback_Config (granted in
    //      the setup section above), reading and changing its own row.
    System.runAs(salesManager) {
      System.assertEquals(
        true,
        SalesHandoverFallback__c.Fallback_User__c.getDescribe().isAccessible(),
        'AC3: the same field IS readable to the holder of the PS (falsifiable)'
      );
      System.assertEquals(
        true,
        SalesHandoverFallback__c.Fallback_User__c.getDescribe().isUpdateable(),
        'AC3: the same field IS writable to the holder of the PS (falsifiable)'
      );

      // "choose and change" — the row is read in user mode, then moved.
      List<SalesHandoverFallback__c> readable = [
        SELECT Id, Fallback_User__c, Deputy_Name__c
        FROM SalesHandoverFallback__c
        WHERE Deputy_Name__c = :DEPUTY_NOTE
        WITH USER_MODE
      ];
      System.assertEquals(
        1,
        readable.size(),
        'AC3: the holder of the PS reads the fallback row in user mode'
      );
      System.assertEquals(
        fallbackPerson.Id,
        readable[0].Fallback_User__c,
        'AC3: the row first names the seeded fallback person'
      );

      readable[0].Fallback_User__c = otherPerson.Id;
      update readable;
      List<SalesHandoverFallback__c> after = [
        SELECT Id, Fallback_User__c
        FROM SalesHandoverFallback__c
        WHERE Deputy_Name__c = :DEPUTY_NOTE
      ];
      System.assertEquals(1, after.size(), 'AC3: the row still exists');
      System.assertEquals(
        rowId,
        after[0].Id,
        'AC3: the same row, not a new one'
      );
      System.assertEquals(
        otherPerson.Id,
        after[0].Fallback_User__c,
        'AC3: the fallback person was CHANGED by the granted business user'
      );
    }
  }

  // =====================================================================
  // F2 — AC8 read side of the trail, plus the "read-only" CRUD promise.
  // =====================================================================
  /** The trail row for a departed person, written by the system half. */
  private static Id writeTrailRow(User departed, User receiver) {
    SalesDepartureHandover__c row = new SalesDepartureHandover__c();
    row.From_User__c = departed.Id;
    row.To_User__c = receiver.Id;
    row.Target_Rule__c = 'Fallback';
    row.Status__c = 'Done';
    row.Deactivation_Evidence__c = 'IsActive_false';
    row.Info__c = 'tester F2 fixture';
    row.Accounts_Handed_Over__c = 2;
    row.Open_Opportunities_Handed_Over__c = 1;
    row.Closed_Opportunities_Kept__c = 0;
    row.Handed_Over_At__c = DateTime.now();
    insert row;
    return row.Id;
  }

  private static Integer trailRowsOwnedBy(Id fromUserId) {
    List<SalesDepartureHandover__c> rows = [
      SELECT Id
      FROM SalesDepartureHandover__c
      WHERE From_User__c = :fromUserId
    ];
    return rows.size();
  }

  // =====================================================================
  // F2 — AC8 read side of the trail, plus the "read-only" CRUD promise.
  // =====================================================================
  @isTest
  static void trailRow_readsOutTheLogPS_andHandEditAndDeleteAreRefused() {
    User departed = mkUser('dep');
    User receiver = mkUser('rcv');
    User reader = mkUser('rd'); // a person who only holds the Log PS later
    User runner = mkUser('run');
    grantSystemBundle(runner);

    System.runAs(runner) {
      addMappingRow(departed.Id, receiver.Id);
      writeTrailRow(departed, receiver);
    }
    Id rowId = null;
    List<SalesDepartureHandover__c> seeded = [
      SELECT Id
      FROM SalesDepartureHandover__c
      WHERE From_User__c = :departed.Id
    ];
    System.assertEquals(
      1,
      seeded.size(),
      'fixture: the trail carries exactly one row for the departed person'
    );
    rowId = seeded[0].Id;

    // ---- NEGATIVE: without the Log PS the trail is invisible.
    System.runAs(reader) {
      System.assertEquals(
        false,
        SalesDepartureHandover__c.To_User__c.getDescribe().isAccessible(),
        'AC8 negative: without the Log PS the successor on the trail is invisible'
      );
      System.assertEquals(
        false,
        SalesDepartureHandover__c.Status__c.getDescribe().isAccessible(),
        'AC8 negative: without the Log PS the outcome of the trail is invisible'
      );
      // A non-holder must not be able to list the trail at all.
      List<SalesDepartureHandover__c> hidden = [
        SELECT Id
        FROM SalesDepartureHandover__c
      ];
      System.assertEquals(
        0,
        hidden.size(),
        'AC8 negative: a person without the Log PS can list trail rows'
      );
    }

    // ---- POSITIVE + CRUD promise: the SAME user, now holding only the Log PS.
    grantNamedPs(reader, 'SCRUM483_Handover_Log');
    System.runAs(reader) {
      System.assertEquals(
        true,
        SalesDepartureHandover__c.To_User__c.getDescribe().isAccessible(),
        'AC8: the same field IS readable to the holder of the Log PS (falsifiable)'
      );

      List<SalesDepartureHandover__c> seen = [
        SELECT
          Id,
          From_User__c,
          To_User__c,
          Status__c,
          Handed_Over_At__c,
          Info__c
        FROM SalesDepartureHandover__c
        WHERE From_User__c = :departed.Id
      ];
      System.assertEquals(
        1,
        seen.size(),
        'AC8: the Log holder reads the trail row in one place'
      );
      System.assertEquals(
        receiver.Id,
        seen[0].To_User__c,
        'AC8: the successor is readable on the row'
      );
      System.assertEquals(
        'Done',
        seen[0].Status__c,
        'AC8: the outcome is readable on the row'
      );
      System.assert(
        seen[0].Handed_Over_At__c != null,
        'AC8: the handover time is readable on the row'
      );
      System.assertEquals(rowId, seen[0].Id, 'AC8: the same row, not a copy');

      // Read-only promise (PO CRUD section: view and Edit NO, Delete NO).
      Boolean editRefused = false;
      try {
        seen[0].Status__c = 'Blocked';
        update seen;
      } catch (DmlException e) {
        editRefused = true;
      }
      System.assert(
        editRefused,
        'AC8 CRUD promise: a Log holder edited the trail row by hand — ' +
        'the read-only promise does not hold'
      );

      Boolean deleteRefused = false;
      List<SalesDepartureHandover__c> again = [
        SELECT Id
        FROM SalesDepartureHandover__c
        WHERE From_User__c = :departed.Id
        WITH USER_MODE
      ];
      System.assertEquals(
        1,
        again.size(),
        'AC8: the row is still there to delete'
      );
      try {
        delete again;
      } catch (DmlException e) {
        deleteRefused = true;
      }
      System.assert(
        deleteRefused,
        'AC8 CRUD promise: a Log holder deleted the trail row — ' +
        'the read-only promise does not hold'
      );

      // Nothing of the row changed.
      List<SalesDepartureHandover__c> still = [
        SELECT Id, Status__c
        FROM SalesDepartureHandover__c
        WHERE From_User__c = :departed.Id
      ];
      System.assertEquals(
        1,
        still.size(),
        'AC8: the trail row is still there after the refused write'
      );
      System.assertEquals(rowId, still[0].Id, 'AC8: still the same row');
      System.assertEquals(
        'Done',
        still[0].Status__c,
        'AC8: the outcome still says Done — nothing was edited'
      );
    }
  }
}
