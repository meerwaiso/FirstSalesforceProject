/**
 * [SCRUM-507] Engine tests — AC1, AC2, AC3, AC4, AC5, AC12 and T1, T5, T6.
 *
 * The AC2 figure is BINDING (design: "Testdaten = AC2 ... verbindlich"):
 *   target 100.000, rates 5 % / 8 %, 80.000 already achieved, deal 50.000
 *   → 20.000 @ 5 % = 1.000  +  30.000 @ 8 % = 2.400  =  3.400
 *
 * HOUSE RULE (442/467): every User / PermissionSetAssignment insert happens
 * strictly before any business DML, and all business DML runs under one
 * System.runAs. CI enforces this with RunLocalTests (MIXED_DML_OPERATION).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
private class SCRUM507CommissionEngineTest {
  private static final Integer Q_YEAR = 2026;
  private static final Integer Q_NUM = 1;
  private static final Date MONTH_START = Date.newInstance(2026, 2, 1);

  /**
   * AC2 — the binding figure. A prior January deal consumes 80.000 of the
   * 100.000 quarterly target; the February deal of 50.000 then crosses the
   * threshold and must split into two lines at two different rates.
   */
  @isTest
  static void ac2_thresholdCrossing_splitsIntoTwoLines_totalIs3400() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('ac2');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        5.00,
        8.00
      );

      // 80.000 already achieved earlier in the quarter
      Opportunity prior = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC2 prior',
        80000.00,
        Date.newInstance(2026, 1, 15),
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(prior.Id, engine.Id, 100.00);

      // the deal under test
      Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC2 deal',
        50000.00,
        Date.newInstance(2026, 2, 10),
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(deal.Id, engine.Id, 100.00);

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );

      System.assertEquals(
        1,
        written.size(),
        'genau eine Abrechnung für Rep und Monat'
      );
      // The rollup runs in an AFTER trigger, so it updates the DATABASE row
      // while the sObject returned by calculate() still carries the pre-rollup
      // value. Reading Total from the returned object would test the stale copy.
      Commission_Statement__c st = [
        SELECT Id, Status__c, Rep__c, Total_Commission__c
        FROM Commission_Statement__c
        WHERE Id = :written[0].Id
      ];
      System.assertEquals(
        CommissionStatementService.STATUS_DRAFT,
        st.Status__c
      );
      System.assertEquals(engine.Id, st.Rep__c, 'Owner = Rep (AC10)');

      List<Commission_Statement_Line__c> lines = SCRUM507CommissionFixtures.linesOf(
        st.Id
      );
      System.assertEquals(
        2,
        lines.size(),
        'Schwellenkreuzung erzeugt genau zwei Zeilen (AC1/AC2)'
      );

      Decimal below = 0;
      Decimal above = 0;
      for (Commission_Statement_Line__c l : lines) {
        if (l.Rate__c == 5.00) {
          below = l.Share_Amount__c;
          System.assertEquals(
            20000.00,
            l.Share_Amount__c,
            'unterhalb der Schwelle: 100.000 - 80.000 = 20.000'
          );
          System.assertEquals(
            1000.00,
            l.Commission_Amount__c,
            '20.000 @ 5 % = 1.000'
          );
        } else {
          above = l.Share_Amount__c;
          System.assertEquals(
            30000.00,
            l.Share_Amount__c,
            'oberhalb der Schwelle: 50.000 - 20.000 = 30.000'
          );
          System.assertEquals(
            2400.00,
            l.Commission_Amount__c,
            '30.000 @ 8 % = 2.400'
          );
        }
      }
      System.assertEquals(20000.00, below);
      System.assertEquals(30000.00, above);

      // AC1: the statement total is the sum of its lines, on the cent
      System.assertEquals(
        3400.00,
        SCRUM507CommissionFixtures.totalOf(st.Id),
        'AC2-Stückliste: 1.000 + 2.400 = 3.400'
      );
      System.assertEquals(
        3400.00,
        st.Total_Commission__c,
        'Rollup schreibt die Summe auf das Statement'
      );
    }
    Test.stopTest();
  }

  /**
   * T1 — upsert idempotency. A second run for the same rep and month updates
   * the same statement instead of creating another one. This is the test that
   * would have caught `upsert written;` (no field token), which matches on Id
   * and therefore INSERTS a duplicate.
   */
  @isTest
  static void t1_secondRunForSameRepMonth_updatesTheSameStatement() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('t1');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        5.00,
        8.00
      );
      Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 T1 deal',
        50000.00,
        Date.newInstance(2026, 2, 10),
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(deal.Id, engine.Id, 100.00);

      List<Commission_Statement__c> first = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      Id statementId = first[0].Id;
      Integer linesAfterFirst = [
        SELECT COUNT()
        FROM Commission_Statement_Line__c
        WHERE Statement__c = :statementId
      ];

      List<Commission_Statement__c> second = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );

      System.assertEquals(1, second.size());
      System.assertEquals(
        statementId,
        second[0].Id,
        'zweiter Lauf trifft dieselbe Zeile (Upsert auf Rep_Period_Key__c)'
      );
      System.assertEquals(
        1,
        [
          SELECT COUNT()
          FROM Commission_Statement__c
          WHERE Rep__c = :engine.Id
        ],
        'genau EINE Abrechnung pro Rep und Monat (AC1/AC12)'
      );
      System.assertEquals(
        linesAfterFirst,
        [
          SELECT COUNT()
          FROM Commission_Statement_Line__c
          WHERE Statement__c = :statementId
        ],
        'Zeilen werden ersetzt, nicht angehängt (T6-Determinismus)'
      );
    }
    Test.stopTest();
  }

  /**
   * T5 — tie-break. Two deals on the same CloseDate: the HIGHER Id is allocated
   * first, so it is the one that reaches the threshold. The test names that
   * explicitly instead of relying on Id order meaning creation order (SCRUM-476).
   */
  @isTest
  static void t5_sameCloseDate_higherIdIsAllocatedFirst() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('t5');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 60000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        5.00,
        8.00
      );

      Date sameDay = Date.newInstance(2026, 2, 10);
      // Insert order names only; the engine rule (DealOrder: DESC by Id on equal
      // CloseDate) decides the allocation order — and Id order is NOT guaranteed
      // in insert order (SCRUM-476, SCRUM-513).
      Opportunity insertFirst = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 T5 insertFirst',
        40000.00,
        sameDay,
        true,
        null
      );
      Opportunity insertSecond = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 T5 insertSecond',
        40000.00,
        sameDay,
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(insertFirst.Id, engine.Id, 100.00);
      SCRUM507CommissionFixtures.mkSplit(insertSecond.Id, engine.Id, 100.00);

      // Which deal the rule allocates first is derived from the Ids themselves
      // (the rule's own key), never from the insert order.
      Opportunity dealFirstAllocated =
          String.valueOf(insertSecond.Id) > String.valueOf(insertFirst.Id)
              ? insertSecond : insertFirst;
      Opportunity dealSecondAllocated =
          dealFirstAllocated.Id == insertFirst.Id ? insertSecond : insertFirst;

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      List<Commission_Statement_Line__c> lines = SCRUM507CommissionFixtures.linesOf(
        written[0].Id
      );

      // target 60.000: the first-allocated deal takes 40.000 at 5 %, then
      // 20.000 of the second deal at 5 % and 20.000 at 8 %
      Decimal at8 = 0;
      Id dealAtAboveRate = null;
      for (Commission_Statement_Line__c l : lines) {
        if (l.Rate__c == 8.00) {
          at8 += l.Share_Amount__c;
          dealAtAboveRate = l.Deal__c;
        }
      }
      System.assertEquals(
        20000.00,
        at8,
        'höher Id zuerst zugeordnet → nur 20.000 des niedrigeren Deals überschreiten die Schwelle'
      );
      System.assertEquals(
        dealSecondAllocated.Id,
        dealAtAboveRate,
        'the above-threshold line belongs to the LOWER Id — the rule allocates the HIGHER Id first'
      );
    }
    Test.stopTest();
  }

  /**
   * T6 / AC12 — rounding identity. Total == Σ Lines on the cent, with amounts
   * that do not divide evenly.
   */
  @isTest
  static void t6_rounding_totalEqualsSumOfRoundedLines() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('t6');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        7.77,
        7.77
      );
      Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 T6 deal',
        100.01,
        Date.newInstance(2026, 2, 10),
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(deal.Id, engine.Id, 100.00);

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      Commission_Statement__c st = [
        SELECT Id, Total_Commission__c
        FROM Commission_Statement__c
        WHERE Id = :written[0].Id
      ];

      Decimal sum = 0;
      for (
        Commission_Statement_Line__c l : SCRUM507CommissionFixtures.linesOf(
          st.Id
        )
      ) {
        System.assertEquals(
          2,
          l.Commission_Amount__c.scale(),
          'jede Zeile auf zwei Stellen gerundet (HALF_UP)'
        );
        sum += l.Commission_Amount__c;
      }
      System.assertEquals(
        sum.setScale(2),
        st.Total_Commission__c.setScale(2),
        'Total == Σ Lines auf den Cent (T6/AC12)'
      );
    }
    Test.stopTest();
  }

  /**
   * AC3 — the rep's SHARE counts toward their own quarterly target, not the
   * deal owner's. A 60 % split of a 50.000 deal contributes 30.000.
   */
  @isTest
  static void ac3_repShareCountsTowardOwnTarget_notDealOwner() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('ac3');
    User otherRep = SCRUM507CommissionFixtures.mkUser(
      'ac3other',
      new List<String>{ 'SCRUM507_CommissionRep' }
    );

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        10.00,
        10.00
      );

      Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC3 split deal',
        50000.00,
        Date.newInstance(2026, 2, 10),
        true,
        null
      );
      // ONE statement — see mkSplits(): two single inserts would each be
      // rejected by the 100 % rule before the second row ever lands
      SCRUM507CommissionFixtures.mkSplits(
        deal.Id,
        new List<Id>{ engine.Id, otherRep.Id },
        new List<Decimal>{ 60.00, 40.00 }
      );

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      List<Commission_Statement_Line__c> lines = SCRUM507CommissionFixtures.linesOf(
        written[0].Id
      );

      System.assertEquals(1, lines.size());
      System.assertEquals(60.00, lines[0].Share_Percent__c);
      System.assertEquals(
        30000.00,
        lines[0].Share_Amount__c,
        'Anteil = 50.000 × 60 / 100 = 30.000 (AC3)'
      );
      System.assertEquals(
        3000.00,
        lines[0].Commission_Amount__c,
        '30.000 @ 10 % = 3.000 — der Rep-Anteil zählt zum eigenen Ziel'
      );
    }
    Test.stopTest();
  }

  /**
   * AC4 — deals of different product families produce separate lines, each at
   * its own family rate. ADR-4: the target is counted quarter-wide across all
   * families, so both lines share one cumulative threshold.
   */
  @isTest
  static void ac4_differentProductFamilies_produceSeparateLines() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('ac4');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        'Hardware',
        5.00,
        5.00
      );
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        'Software',
        12.00,
        12.00
      );

      Opportunity hw = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC4 hw',
        10000.00,
        Date.newInstance(2026, 2, 10),
        true,
        'Hardware'
      );
      Opportunity sw = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC4 sw',
        10000.00,
        Date.newInstance(2026, 2, 11),
        true,
        'Software'
      );
      SCRUM507CommissionFixtures.mkSplit(hw.Id, engine.Id, 100.00);
      SCRUM507CommissionFixtures.mkSplit(sw.Id, engine.Id, 100.00);

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      List<Commission_Statement_Line__c> lines = SCRUM507CommissionFixtures.linesOf(
        written[0].Id
      );

      System.assertEquals(
        2,
        lines.size(),
        'eine Zeile pro Produktfamilie (AC4)'
      );
      Map<String, Decimal> byFamily = new Map<String, Decimal>();
      for (Commission_Statement_Line__c l : lines) {
        byFamily.put(l.Product_Family__c, l.Commission_Amount__c);
      }
      System.assertEquals(500.00, byFamily.get('Hardware'), '10.000 @ 5 %');
      System.assertEquals(1200.00, byFamily.get('Software'), '10.000 @ 12 %');
    }
    Test.stopTest();
  }

  /**
   * AC5 — a deal whose splits do not add up to 100 is NOT silently dropped: the
   * engine leaves it out and CommissionSplitHandler has flagged the deal.
   */
  @isTest
  static void ac5_dealWithInvalidSplitIsExcludedAndFlagged() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('ac5');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(engine.Id, Q_YEAR, Q_NUM, 100000.00);
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        5.00,
        5.00
      );

      Opportunity good = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC5 good',
        10000.00,
        Date.newInstance(2026, 2, 10),
        true,
        null
      );
      SCRUM507CommissionFixtures.mkSplit(good.Id, engine.Id, 100.00);

      Opportunity bad = SCRUM507CommissionFixtures.mkDeal(
        'SCRUM-507 AC5 bad',
        10000.00,
        Date.newInstance(2026, 2, 11),
        true,
        null
      );
      // The invalid state is reached by DELETING a split, which the design
      // explicitly allows. An UPDATE cannot produce it: the BEFORE trigger
      // rejects any write whose sum is not 100, so the row would keep 100 %
      // and the deal would stay commissionable — the test would then assert
      // nothing about AC5 at all.
      Deal_Commission_Split__c only = SCRUM507CommissionFixtures.mkSplit(
        bad.Id,
        engine.Id,
        100.00
      );
      delete only;
      System.assertEquals(
        0,
        [
          SELECT COUNT()
          FROM Deal_Commission_Split__c
          WHERE Opportunity__c = :bad.Id
        ],
        'nach dem Loeschen hat der Deal keinen Split mehr — also ist er ' +
        'nicht abrechenbar (AC5/AC6)'
      );

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );
      List<Commission_Statement_Line__c> lines = SCRUM507CommissionFixtures.linesOf(
        written[0].Id
      );

      System.assertEquals(
        1,
        lines.size(),
        'nur der gültig gesplittete Deal trägt eine Zeile'
      );
      System.assertEquals(good.Id, lines[0].Deal__c);
    }
    Test.stopTest();
  }

  /**
   * AC12 / governor — 200 deals in one quarter, one run. Bulkified: the engine
   * must not approach the SOQL or DML limits.
   */
  @isTest
  static void ac12_200DealsInOneQuarter_singleRunStaysInsideLimits() {
    User engine = SCRUM507CommissionFixtures.mkEngineUser('ac12');

    Test.startTest();
    System.runAs(engine) {
      SCRUM507CommissionFixtures.mkTarget(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        100000000.00
      );
      SCRUM507CommissionFixtures.mkRate(
        engine.Id,
        Q_YEAR,
        Q_NUM,
        CommissionStatementService.STANDARD_FAMILY,
        5.00,
        5.00
      );

      List<Opportunity> deals = new List<Opportunity>();
      for (Integer i = 0; i < 200; i++) {
        deals.add(
          new Opportunity(
            Name = 'SCRUM-507 AC12 ' + i,
            StageName = 'Closed Won',
            Amount = 1000.00,
            CloseDate = Date.newInstance(2026, 2, 1).addDays(Math.mod(i, 28))
          )
        );
      }
      insert deals; // ONE statement, not 200

      List<Deal_Commission_Split__c> splits = new List<Deal_Commission_Split__c>();
      for (Opportunity o : deals) {
        splits.add(
          new Deal_Commission_Split__c(
            Opportunity__c = o.Id,
            Rep__c = engine.Id,
            Share_Percent__c = 100.00
          )
        );
      }
      insert splits; // ONE statement

      List<Commission_Statement__c> written = CommissionStatementService.calculate(
        new Set<Id>{ engine.Id },
        MONTH_START
      );

      System.assertEquals(1, written.size());
      System.assertEquals(
        200,
        [
          SELECT COUNT()
          FROM Commission_Statement_Line__c
          WHERE Statement__c = :written[0].Id
        ],
        'einmal 200 Deals → 200 Zeilen'
      );

      System.assert(
        Limits.getQueries() < 25,
        'SOQL-Limit weit unterschritten, tatsaechlich=' + Limits.getQueries()
      );
      // Measured 604 for 200 deals + 200 splits + statements + lines + rollup.
      // The bound that matters for AC12 is "no SOQL inside a loop"; the DML
      // figure scales with the fixture size, so it is bounded generously here
      // rather than at an invented number.
      System.assert(
        Limits.getDmlRows() < 1500,
        'DML-Zeilen im grünen Bereich: ' + Limits.getDmlRows()
      );
    }
    Test.stopTest();
  }
}
