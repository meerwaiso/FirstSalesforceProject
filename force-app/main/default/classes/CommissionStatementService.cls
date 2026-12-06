/**
 * [SCRUM-507] CommissionStatementService — the commission engine (design:
 * "Engine-Algorithmus", the core of the ticket).
 *
 * Builds exactly one statement per rep and calendar month from that rep's won
 * deals, with tiered rates against the quarterly target, product-family rates,
 * rep splits, clawbacks inside a 90-day window and a manager approval lock.
 *
 * THE TIER (AC2, binding test data: target 100000, 5 % / 8 %, 80000 already
 * booked, deal 50000 -> 20000 @ 5 % = 1000 plus 30000 @ 8 % = 2400 = 3400):
 *   the rep's cumulative qualified sales runs over the WHOLE QUARTER, not over
 *   the month, so deals closed in earlier months of the same quarter already
 *   consume the target. A deal that crosses the threshold produces TWO lines —
 *   below and above — so that every line carries exactly one applied rate (AC1)
 *   and the AC2 breakdown is directly representable.
 *
 * QUALIFIED SALES (AC3): deal.Amount x the rep's own share percent / 100. The
 * rep's share counts toward the REP's target, not toward the deal owner's.
 *
 * CLAWBACK (AC7 + the PO rule OP3, confirmed in comment 24330):
 *   original month Approved   -> negative line in the event month, at the rate of
 *                                the original line(s); the past month stays
 *                                untouched
 *   original month Draft      -> NO negative line, the original month is
 *                                recalculated instead (otherwise the amount would
 *                                be counted twice)
 *   event more than 90 days after the deal's CloseDate -> ignored (T4)
 *
 * WRITE (AC12): statements are upserted, so an overlapping run collides on the
 * unique Rep_Period_Key__c instead of creating a second statement; lines are
 * replaced by delete+insert, which is what makes "Total == sum(lines)" hold
 * deterministically. An Approved statement is never touched.
 *
 * GOVERNOR: every source is read once before the loops; no SOQL and no DML
 * inside a loop (design Governor section).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionStatementService {
  public static final String STATUS_DRAFT = 'Draft';
  public static final String STATUS_APPROVED = 'Approved';

  /** Literal family of the default rate row of a rep/quarter (AC4). */
  public static final String STANDARD_FAMILY = 'Standard';

  /** AC7 / T4: day 89 still claws back, day 91 does not. */
  public static final Integer CLAWBACK_WINDOW_DAYS = 90;

  /** T2: the lock message the trigger guard reports. */
  public static final String MSG_LOCKED = 'Abgeschlossen — gesperrt: eine freigegebene Abrechnung kann nicht mehr geaendert werden.';
  public static final String MSG_ALREADY_APPROVED = 'Bereits freigegeben — eine Freigaebe laesst sich nicht wiederholen.';
  public static final String MSG_NOT_MANAGER = 'Keine Freigabe-berechtigung: nur der Vorgesetzte des Vertrieblers darf freigeben.';
  public static final String MSG_NOT_FOUND = 'Abrechnung nicht gefunden.';

  private static final Integer SCALE = 2;

  // ------------------------------------------------------------------ //
  //  Public API                                                          //
  // ------------------------------------------------------------------ //

  /**
   * Calculates (or recalculates) the statement of every given rep for the
   * month that starts at monthFirst. Approved statements are skipped.
   *
   * @return the statements that were written
   */
  public static List<Commission_Statement__c> calculate(
    Set<Id> repIds,
    Date monthFirst
  ) {
    List<Commission_Statement__c> written = new List<Commission_Statement__c>();
    if (repIds == null || repIds.isEmpty() || monthFirst == null) {
      return written;
    }

    Date monthStart = monthFirst.toStartOfMonth();
    Date quarterStart = quarterStart(monthStart);
    Date quarterEnd = quarterStart.addMonths(3).addDays(-1);
    Integer qYear = quarterStart.year();
    Integer qNum = quarterNumber(quarterStart);

    Model model = load(
      repIds,
      quarterStart,
      quarterEnd,
      monthStart,
      qYear,
      qNum
    );

    List<Plan> plans = new List<Plan>();
    for (Id repId : repIds) {
      Plan plan = buildPlan(repId, monthStart, model);
      if (plan != null) {
        plans.add(plan);
        written.add(plan.statement);
      }
    }
    if (plans.isEmpty()) {
      return written;
    }

    // ---- write the statements ----
    // The field token is NOT optional here. `upsert written;` matches on the
    // record's Id (Apex Reference, "upsert DML operation"), which for a new
    // statement is null — so a second run for the same rep and month would
    // INSERT a duplicate instead of updating, and AC1/AC12 would fail.
    // Matching on the External ID + Unique token Rep_Period_Key__c is what
    // makes the run idempotent; because the field is Unique, no View All
    // permission is needed for the match to be safe.
    upsert written Commission_Statement__c.Rep_Period_Key__c;

    Set<Id> statementIds = new Set<Id>();
    for (Commission_Statement__c s : written) {
      statementIds.add(s.Id);
    }

    // ---- replace the lines: delete + insert is what keeps the total
    //      deterministic instead of accumulating (AC12, T6) ----
    List<Commission_Statement_Line__c> stale = [
      SELECT Id
      FROM Commission_Statement_Line__c
      WHERE Statement__c IN :statementIds
    ];
    if (!stale.isEmpty()) {
      delete stale;
    }

    List<Commission_Statement_Line__c> fresh = new List<Commission_Statement_Line__c>();
    for (Plan plan : plans) {
      for (Commission_Statement_Line__c l : plan.lines) {
        l.Statement__c = plan.statement.Id;
        // Statement__c is a Lookup, not master-detail, so the line no longer
        // inherits the statement's sharing. Handing it the same owner the
        // statement already gets keeps the rep able to read their own positions
        // under the line object's Private OWD.
        l.OwnerId = plan.statement.OwnerId;
        fresh.add(l);
      }
    }
    if (!fresh.isEmpty()) {
      insert fresh;
    }

    injectManagerShares(written, model);
    injectLineManagerShares(fresh, written, model);

    return written;
  }

  /**
   * Approves a statement (AC9). Only the rep's manager may approve, only a
   * Draft statement, and this is the single write path that passes the lock
   * guard (ADR-5).
   */
  public static Commission_Statement__c approve(Id statementId) {
    Commission_Statement__c s = findStatement(statementId);
    if (s == null) {
      throw new CommissionStatementException(MSG_NOT_FOUND);
    }
    if (s.Status__c == STATUS_APPROVED) {
      throw new CommissionStatementException(MSG_ALREADY_APPROVED);
    }
    if (s.Rep__c == null) {
      throw new CommissionStatementException(MSG_NOT_MANAGER);
    }

    User rep = [SELECT Id, ManagerId FROM User WHERE Id = :s.Rep__c LIMIT 1];
    if (rep.ManagerId == null || rep.ManagerId != UserInfo.getUserId()) {
      throw new CommissionStatementException(MSG_NOT_MANAGER);
    }

    Commission_Statement__c approval = new Commission_Statement__c(
      Id = s.Id,
      Status__c = STATUS_APPROVED,
      Approved_By__c = UserInfo.getUserId(),
      Approved_Date__c = DateTime.now()
    );

    CommissionLockGuard.begin();
    try {
      update approval;
    } finally {
      CommissionLockGuard.clear();
    }

    return findStatement(statementId);
  }

  /**
   * Recalculates one statement. Only allowed while it is Draft (AC8): after
   * approval nothing changes any more and a correction is booked in the
   * following month.
   */
  public static void regenerate(Id statementId) {
    Commission_Statement__c s = findStatement(statementId);
    if (s == null) {
      throw new CommissionStatementException(MSG_NOT_FOUND);
    }
    if (s.Status__c == STATUS_APPROVED) {
      throw new CommissionStatementException(MSG_LOCKED);
    }
    calculate(new Set<Id>{ s.Rep__c }, s.Period_Month__c);
  }

  /**
   * [SCRUM-507] AC8 / F1 — synchronous pre-check for a manual regeneration.
   *
   * Runs WITHOUT sharing (this class is `without sharing`) so a Read-only
   * SalesOps user can get fast, clear feedback (NOT_FOUND / LOCKED) BEFORE the
   * recalculation batch is enqueued. The recalculation itself happens in
   * CommissionStatementRecalcBatch (system context), because a synchronous
   * recalc by SalesOps would die on object CRUD — the PS is Read-only on
   * statements per the PO spec and must stay that way.
   *
   * @return 'OK' | 'NOT_FOUND' | 'LOCKED'
   */
  public static String checkRegenerate(Id statementId) {
    Commission_Statement__c s = findStatement(statementId);
    if (s == null) {
      return 'NOT_FOUND';
    }
    if (s.Status__c == STATUS_APPROVED) {
      return 'LOCKED';
    }
    return 'OK';
  }

  // ------------------------------------------------------------------ //
  //  Model                                                               //
  // ------------------------------------------------------------------ //

  /** One statement plus the lines that belong to it. */
  private class Plan {
    Commission_Statement__c statement;
    List<Commission_Statement_Line__c> lines;
  }

  private class SplitRow {
    Id dealId;
    Decimal pct;
  }

  /** SCRUM-476 lesson: Id order is NOT creation order, so the tie-break is
   *  stated explicitly. Design T5: with two deals on the same CloseDate the
   *  HIGHER Id is allocated first — hence DESCENDING by Id here. (An earlier
   *  revision of this comparator sorted ascending, which contradicted both the
   *  design and its own comment.) */
  private class DealOrder implements Comparator<Opportunity> {
    public Integer compare(Opportunity a, Opportunity b) {
      if (a.CloseDate != b.CloseDate) {
        return a.CloseDate < b.CloseDate ? -1 : 1;
      }
      return String.valueOf(a.Id) > String.valueOf(b.Id) ? -1 : 1;
    }
  }

  private class Model {
    Map<Id, List<SplitRow>> splitsByRep = new Map<Id, List<SplitRow>>();
    // clawback originals that may sit in an EARLIER quarter (AC7 window)
    Map<Id, Opportunity> clawbackDeals = new Map<Id, Opportunity>();
    Map<Id, Decimal> dealTotals = new Map<Id, Decimal>();
    Map<Id, Map<Id, Decimal>> pctByDealRep = new Map<Id, Map<Id, Decimal>>();
    Map<Id, Opportunity> deals = new Map<Id, Opportunity>();
    Map<Id, Decimal> targets = new Map<Id, Decimal>();
    Map<String, Commission_Rate__c> rates = new Map<String, Commission_Rate__c>();
    Map<Id, List<Commission_Event__c>> eventsByRep = new Map<Id, List<Commission_Event__c>>();
    Map<String, Commission_Statement__c> statementsByKey = new Map<String, Commission_Statement__c>();
    Map<Id, List<Commission_Statement_Line__c>> linesByStatement = new Map<Id, List<Commission_Statement_Line__c>>();
    Map<Id, User> reps = new Map<Id, User>();
  }

  // ------------------------------------------------------------------ //
  //  Loading — one query per source, all of them before any loop          //
  // ------------------------------------------------------------------ //

  private static Model load(
    Set<Id> repIds,
    Date quarterStart,
    Date quarterEnd,
    Date monthStart,
    Integer qYear,
    Integer qNum
  ) {
    Model m = new Model();

    m.reps = new Map<Id, User>(
      [
        SELECT Id, ManagerId, Department, Name
        FROM User
        WHERE Id IN :repIds
      ]
    );

    List<Deal_Commission_Split__c> mySplits = [
      SELECT Opportunity__c, Rep__c, Share_Percent__c
      FROM Deal_Commission_Split__c
      WHERE Rep__c IN :repIds
    ];

    Set<Id> dealIds = new Set<Id>();
    for (Deal_Commission_Split__c s : mySplits) {
      if (s.Opportunity__c != null) {
        dealIds.add(s.Opportunity__c);
      }
    }

    if (!dealIds.isEmpty()) {
      // every split of those deals, so a deal whose rows add up to
      // something other than 100 can be recognised as not commissionable
      // (AC6) instead of being silently dropped
      for (AggregateResult ar : [
        SELECT Opportunity__c dealId, SUM(Share_Percent__c) total
        FROM Deal_Commission_Split__c
        WHERE Opportunity__c IN :dealIds
        GROUP BY Opportunity__c
      ]) {
        Decimal t = (Decimal) ar.get('total');
        m.dealTotals.put((Id) ar.get('dealId'), t == null ? 0 : t);
      }
      for (Deal_Commission_Split__c s : [
        SELECT Opportunity__c, Rep__c, Share_Percent__c
        FROM Deal_Commission_Split__c
        WHERE Opportunity__c IN :dealIds
      ]) {
        if (!m.pctByDealRep.containsKey(s.Opportunity__c)) {
          m.pctByDealRep.put(s.Opportunity__c, new Map<Id, Decimal>());
        }
        m.pctByDealRep.get(s.Opportunity__c).put(s.Rep__c, s.Share_Percent__c);
      }
      // NOTE: deliberately NO IsWon filter here. A deal that was cancelled
      // is no longer IsWon, and exactly those deals are the clawback
      // originals — filtering here would silently drop every clawback.
      // The tier calculation below checks IsWon per deal instead.
      for (Opportunity o : [
        SELECT
          Id,
          Name,
          OrderNumber__c,
          Amount,
          CloseDate,
          IsWon,
          StageName,
          Commission_Product_Family__c
        FROM Opportunity
        WHERE
          Id IN :dealIds
          AND CloseDate != NULL
          AND CloseDate >= :quarterStart
          AND CloseDate <= :quarterEnd
      ]) {
        m.deals.put(o.Id, o);
      }
    }

    for (SplitRowHolder h : buildSplitRows(mySplits)) {
      if (!m.splitsByRep.containsKey(h.repId)) {
        m.splitsByRep.put(h.repId, new List<SplitRow>());
      }
      SplitRow row = new SplitRow();
      row.dealId = h.dealId;
      row.pct = h.pct;
      m.splitsByRep.get(h.repId).add(row);
    }

    for (Rep_Quarterly_Target__c t : [
      SELECT Rep__c, Target_Amount__c
      FROM Rep_Quarterly_Target__c
      WHERE
        Rep__c IN :repIds
        AND Quarter_Year__c = :qYear
        AND Quarter_Number__c = :qNum
    ]) {
      m.targets.put(
        t.Rep__c,
        t.Target_Amount__c == null ? 0 : t.Target_Amount__c
      );
    }

    for (Commission_Rate__c r : [
      SELECT Rep__c, Product_Family__c, Base_Rate__c, Above_Target_Rate__c
      FROM Commission_Rate__c
      WHERE
        Rep__c IN :repIds
        AND Quarter_Year__c = :qYear
        AND Quarter_Number__c = :qNum
    ]) {
      m.rates.put(rateKey(r.Rep__c, normaliseFamily(r.Product_Family__c)), r);
    }

    Date monthEnd = monthStart.addMonths(1);
    for (Commission_Event__c e : [
      SELECT
        Id,
        Deal__c,
        Rep__c,
        Event_Type__c,
        Previous_Amount__c,
        New_Amount__c,
        CreatedDate
      FROM Commission_Event__c
      WHERE
        Rep__c IN :repIds
        AND CreatedDate >= :monthStart
        AND CreatedDate < :monthEnd
    ]) {
      if (!m.eventsByRep.containsKey(e.Rep__c)) {
        m.eventsByRep.put(e.Rep__c, new List<Commission_Event__c>());
      }
      m.eventsByRep.get(e.Rep__c).add(e);
    }

    // ---- clawback originals, which the 90-day window can pull out of an
    //      earlier quarter. One query each, still outside any loop.
    Set<Id> eventDealIds = new Set<Id>();
    Set<Id> eventRepIds = new Set<Id>();
    for (Commission_Event__c e : allEvents(m)) {
      if (e.Deal__c != null) {
        eventDealIds.add(e.Deal__c);
        eventRepIds.add(e.Rep__c);
      }
    }
    if (!eventDealIds.isEmpty()) {
      for (Opportunity o : [
        SELECT
          Id,
          Name,
          OrderNumber__c,
          Amount,
          CloseDate,
          IsWon,
          StageName,
          Commission_Product_Family__c
        FROM Opportunity
        WHERE Id IN :eventDealIds AND CloseDate != NULL
      ]) {
        m.clawbackDeals.put(o.Id, o);
      }
      // the original month's statement is the clawback base (OP3: it must
      // be Approved, otherwise that month is simply recalculated)
      Set<Date> originalMonths = new Set<Date>();
      for (Opportunity o : m.clawbackDeals.values()) {
        originalMonths.add(o.CloseDate.toStartOfMonth());
      }
      for (Commission_Statement__c s2 : [
        SELECT
          Id,
          Rep__c,
          Period_Month__c,
          Status__c,
          Rep_Period_Key__c,
          OwnerId,
          Team_Name__c,
          Total_Commission__c
        FROM Commission_Statement__c
        WHERE Rep__c IN :eventRepIds AND Period_Month__c IN :originalMonths
      ]) {
        m.statementsByKey.put(statementKey(s2.Rep__c, s2.Period_Month__c), s2);
      }
      // NOTE: the lines of these originals are deliberately NOT loaded here.
      // The block below builds its id set from statementsByKey.values(), which
      // by now already contains the originals — querying them twice would
      // append every line a second time and double the clawback allocation
      // base (the containsKey guard only stops the list from being recreated,
      // not the append).
    }

    // statements of the reps for the whole quarter: the current month is the
    // one being written, the earlier months are the clawback originals
    for (Commission_Statement__c s : [
      SELECT
        Id,
        Rep__c,
        Period_Month__c,
        Status__c,
        Rep_Period_Key__c,
        OwnerId,
        Team_Name__c,
        Total_Commission__c
      FROM Commission_Statement__c
      WHERE
        Rep__c IN :repIds
        AND Period_Month__c >= :quarterStart
        AND Period_Month__c <= :quarterEnd
    ]) {
      m.statementsByKey.put(statementKey(s.Rep__c, s.Period_Month__c), s);
    }

    Set<Id> quarterStatementIds = new Set<Id>();
    for (Commission_Statement__c s : m.statementsByKey.values()) {
      quarterStatementIds.add(s.Id);
    }
    if (!quarterStatementIds.isEmpty()) {
      for (Commission_Statement_Line__c l : [
        SELECT
          Id,
          Statement__c,
          Deal__c,
          Rep__c,
          Share_Amount__c,
          Rate__c,
          Commission_Amount__c,
          Share_Percent__c
        FROM Commission_Statement_Line__c
        WHERE Statement__c IN :quarterStatementIds
      ]) {
        if (!m.linesByStatement.containsKey(l.Statement__c)) {
          m.linesByStatement.put(
            l.Statement__c,
            new List<Commission_Statement_Line__c>()
          );
        }
        m.linesByStatement.get(l.Statement__c).add(l);
      }
    }

    return m;
  }

  private class SplitRowHolder {
    Id repId;
    Id dealId;
    Decimal pct;
  }

  /** Flat list of every loaded event — the clawback deal lookup needs one pass
   *  over all reps, not a loop of queries. */
  private static List<Commission_Event__c> allEvents(Model m) {
    List<Commission_Event__c> out = new List<Commission_Event__c>();
    for (List<Commission_Event__c> per : m.eventsByRep.values()) {
      out.addAll(per);
    }
    return out;
  }

  private static List<SplitRowHolder> buildSplitRows(
    List<Deal_Commission_Split__c> splits
  ) {
    List<SplitRowHolder> out = new List<SplitRowHolder>();
    for (Deal_Commission_Split__c s : splits) {
      if (s.Rep__c == null || s.Opportunity__c == null) {
        continue;
      }
      SplitRowHolder h = new SplitRowHolder();
      h.repId = s.Rep__c;
      h.dealId = s.Opportunity__c;
      h.pct = s.Share_Percent__c == null ? 0 : s.Share_Percent__c;
      out.add(h);
    }
    return out;
  }

  // ------------------------------------------------------------------ //
  //  Building one statement                                              //
  // ------------------------------------------------------------------ //

  private static Plan buildPlan(Id repId, Date monthStart, Model model) {
    Commission_Statement__c existing = model.statementsByKey.get(
      statementKey(repId, monthStart)
    );
    if (existing != null && existing.Status__c == STATUS_APPROVED) {
      // AC8/AC9: an approved statement never changes; a correction is
      // booked in the following month as a clawback line
      return null;
    }

    List<Commission_Statement_Line__c> lines = new List<Commission_Statement_Line__c>();

    // ---- 1. the rep's commissionable won deals of the quarter ----
    List<Opportunity> quarterDeals = new List<Opportunity>();
    List<SplitRow> mySplits = model.splitsByRep.containsKey(repId)
      ? model.splitsByRep.get(repId)
      : new List<SplitRow>();

    for (SplitRow row : mySplits) {
      Opportunity o = model.deals.get(row.dealId);
      if (o == null) {
        continue; // closed outside the quarter, or no deal row
      }
      if (o.IsWon != true) {
        // a cancelled deal is no longer won: it earns nothing here, its
        // clawback is handled in step 3
        continue;
      }
      Decimal total = model.dealTotals.containsKey(row.dealId)
        ? model.dealTotals.get(row.dealId)
        : 0;
      if (total.setScale(SCALE) != 100.00.setScale(SCALE)) {
        // AC6: flagged on the deal by CommissionSplitHandler, not dropped
        // silently — the engine leaves it out of the calculation
        continue;
      }
      quarterDeals.add(o);
    }
    quarterDeals.sort(new DealOrder());

    // ---- 2. tiered calculation over the whole quarter ----
    Decimal target = model.targets.containsKey(repId)
      ? model.targets.get(repId)
      : 0;
    Decimal cumulative = 0;
    Date monthEnd = monthStart.addMonths(1).addDays(-1);

    for (Opportunity o : quarterDeals) {
      Decimal pct = pctFor(model, o.Id, repId);
      if (pct == null) {
        continue;
      }
      Decimal amount = o.Amount == null ? 0 : o.Amount;
      Decimal share = amount * pct / 100;

      Decimal headroom = target - cumulative;
      if (headroom < 0) {
        headroom = 0;
      }
      Decimal belowPortion = share < headroom ? share : headroom;
      Decimal abovePortion = share - belowPortion;

      cumulative += share;

      // only the deals of THIS month produce lines; the earlier months of
      // the quarter already consumed the target and were billed there
      if (o.CloseDate < monthStart || o.CloseDate > monthEnd) {
        continue;
      }

      String family = normaliseFamily(o.Commission_Product_Family__c);
      Commission_Rate__c rate = model.rates.containsKey(rateKey(repId, family))
        ? model.rates.get(rateKey(repId, family))
        : model.rates.get(rateKey(repId, STANDARD_FAMILY));
      if (rate == null) {
        // no rate configured for this rep/quarter at all — nothing may be
        // invented here, so the deal yields no line
        continue;
      }

      String dealNumber = String.isBlank(o.OrderNumber__c)
        ? o.Name
        : o.OrderNumber__c;

      if (belowPortion > 0) {
        lines.add(
          buildLine(
            repId,
            o,
            dealNumber,
            family,
            pct,
            belowPortion,
            rate.Base_Rate__c
          )
        );
      }
      if (abovePortion > 0) {
        lines.add(
          buildLine(
            repId,
            o,
            dealNumber,
            family,
            pct,
            abovePortion,
            rate.Above_Target_Rate__c
          )
        );
      }
    }

    // ---- 3. clawbacks (AC7 + OP3) ----
    lines.addAll(buildClawbackLines(repId, monthStart, model));

    // ---- 4. the statement row itself ----
    User rep = model.reps.get(repId);
    Commission_Statement__c statement = existing == null
      ? new Commission_Statement__c()
      : new Commission_Statement__c(Id = existing.Id);

    statement.Rep__c = repId;
    statement.Period_Month__c = monthStart;
    statement.Rep_Period_Key__c = periodKey(repId, monthStart);
    statement.OwnerId = repId;
    statement.Team_Name__c = teamName(rep);
    if (existing == null) {
      statement.Status__c = STATUS_DRAFT;
    }
    // The total is written HERE and not left to the rollup trigger alone: the
    // rollup fires on LINE dml, so a statement whose lines are all empty (a
    // month with no commissionable deal and no clawback) would never trigger it and
    // would keep Total_Commission__c = null. Summing the already-rounded lines
    // is exactly what T6 requires. The rollup still runs afterwards and finds
    // nothing to change, so the two writers agree instead of competing.
    Decimal total = 0;
    for (Commission_Statement_Line__c l : lines) {
      total += l.Commission_Amount__c == null ? 0 : l.Commission_Amount__c;
    }
    statement.Total_Commission__c = total.setScale(SCALE);

    Plan plan = new Plan();
    plan.statement = statement;
    plan.lines = lines;
    return plan;
  }

  private static List<Commission_Statement_Line__c> buildClawbackLines(
    Id repId,
    Date monthStart,
    Model model
  ) {
    List<Commission_Statement_Line__c> out = new List<Commission_Statement_Line__c>();
    List<Commission_Event__c> events = model.eventsByRep.containsKey(repId)
      ? model.eventsByRep.get(repId)
      : new List<Commission_Event__c>();

    for (Commission_Event__c e : events) {
      Opportunity deal = model.deals.containsKey(e.Deal__c)
        ? model.deals.get(e.Deal__c)
        : model.clawbackDeals.get(e.Deal__c);
      if (deal == null || deal.CloseDate == null) {
        continue;
      }

      // T4: the window runs from the deal's CloseDate to the event.
      // MEASURED on Test-Org (sf apex run): a.daysBetween(b) is NEGATIVE
      // when b lies before a — Date.newInstance(2026,4,16)
      // .daysBetween(Date.newInstance(2026,1,15)) == -91, while the reverse
      // order yields +91. The original operand order therefore produced a
      // negative day count, `days > 90` could never be true, and EVERY
      // event clawed back regardless of age. Operands are now in the
      // measured-correct order: CloseDate.daysBetween(eventDate).
      Integer days = deal.CloseDate.daysBetween(e.CreatedDate.date());
      if (days > CLAWBACK_WINDOW_DAYS) {
        continue;
      }

      Date originalMonth = deal.CloseDate.toStartOfMonth();
      if (originalMonth == monthStart) {
        continue; // same month: a recalculation, not a clawback
      }

      Commission_Statement__c original = model.statementsByKey.get(
        statementKey(repId, originalMonth)
      );
      if (original == null) {
        continue; // nothing was ever booked for that month
      }
      if (original.Status__c != STATUS_APPROVED) {
        // OP3 rule: an unapproved month is recalculated, so no negative
        // line may be created here — that would count it twice
        continue;
      }

      List<Commission_Statement_Line__c> originalLines = model.linesByStatement.containsKey(
          original.Id
        )
        ? model.linesByStatement.get(original.Id)
        : new List<Commission_Statement_Line__c>();

      List<Commission_Statement_Line__c> mine = new List<Commission_Statement_Line__c>();
      for (Commission_Statement_Line__c l : originalLines) {
        if (l.Deal__c == e.Deal__c && l.Rep__c == repId) {
          mine.add(l);
        }
      }
      if (mine.isEmpty()) {
        continue;
      }

      // struck deal amount: a cancellation takes the whole deal back, a
      // reduction only the difference
      Decimal previous = e.Previous_Amount__c == null
        ? 0
        : e.Previous_Amount__c;
      Decimal struck = e.Event_Type__c == 'Cancelled'
        ? previous
        : previous - (e.New_Amount__c == null ? 0 : e.New_Amount__c);
      if (struck <= 0) {
        continue;
      }

      Decimal pct = pctFor(model, e.Deal__c, repId);
      if (pct == null) {
        continue;
      }
      Decimal struckShare = struck * pct / 100;

      Decimal originalShareTotal = 0;
      for (Commission_Statement_Line__c l : mine) {
        originalShareTotal += l.Share_Amount__c == null ? 0 : l.Share_Amount__c;
      }
      if (originalShareTotal <= 0) {
        continue;
      }

      String dealNumber = String.isBlank(deal.OrderNumber__c)
        ? deal.Name
        : deal.OrderNumber__c;
      String family = normaliseFamily(deal.Commission_Product_Family__c);

      // allocate the struck share over the original lines in proportion to
      // their share amount, so a threshold-split deal claws back at the
      // rate each of its lines actually used
      for (Commission_Statement_Line__c l : mine) {
        Decimal lineShare = l.Share_Amount__c == null ? 0 : l.Share_Amount__c;
        if (lineShare <= 0) {
          continue;
        }
        Decimal allocated = struckShare * lineShare / originalShareTotal;
        Decimal rateValue = l.Rate__c == null ? 0 : l.Rate__c;

        out.add(
          new Commission_Statement_Line__c(
            Rep__c = repId,
            Deal__c = e.Deal__c,
            Deal_Number__c = dealNumber,
            Close_Date__c = deal.CloseDate,
            Product_Family__c = family,
            Line_Type__c = 'Clawback',
            Share_Percent__c = l.Share_Percent__c,
            Rate__c = rateValue,
            Share_Amount__c = -allocated.setScale(SCALE, RoundingMode.HALF_UP),
            Commission_Amount__c = -(allocated *
              rateValue /
              100)
              .setScale(SCALE, RoundingMode.HALF_UP)
          )
        );
      }
    }

    return out;
  }

  private static Commission_Statement_Line__c buildLine(
    Id repId,
    Opportunity o,
    String dealNumber,
    String family,
    Decimal pct,
    Decimal shareAmount,
    Decimal rateValue
  ) {
    Decimal rate = rateValue == null ? 0 : rateValue;
    Decimal roundedShare = shareAmount.setScale(SCALE, RoundingMode.HALF_UP);
    return new Commission_Statement_Line__c(
      Rep__c = repId,
      Deal__c = o.Id,
      Deal_Number__c = dealNumber,
      Close_Date__c = o.CloseDate,
      Product_Family__c = family,
      Line_Type__c = 'Commission',
      Share_Percent__c = pct,
      Rate__c = rate,
      Share_Amount__c = roundedShare,
      Commission_Amount__c = (roundedShare *
        rate /
        100)
        .setScale(SCALE, RoundingMode.HALF_UP)
    );
  }

  // ------------------------------------------------------------------ //
  //  Sharing (ADR-3): the manager reaches the team through share rows     //
  // ------------------------------------------------------------------ //

  private static void injectManagerShares(
    List<Commission_Statement__c> statements,
    Model model
  ) {
    Map<Id, Id> statementToManager = new Map<Id, Id>();
    for (Commission_Statement__c s : statements) {
      User rep = model.reps.get(s.Rep__c);
      if (rep != null && rep.ManagerId != null) {
        statementToManager.put(s.Id, rep.ManagerId);
      }
    }
    if (statementToManager.isEmpty()) {
      return;
    }

    List<Commission_Statement__Share> shares = new List<Commission_Statement__Share>();
    for (Commission_Statement__c s : statements) {
      if (statementToManager.containsKey(s.Id)) {
        shares.add(
          new Commission_Statement__Share(
            ParentId = s.Id,
            UserOrGroupId = statementToManager.get(s.Id),
            AccessLevel = 'Edit',
            RowCause = 'Manual'
          )
        );
      }
    }
    if (!shares.isEmpty()) {
      // a share row that already exists must not break a regeneration run
      Database.insert(shares, false);
    }
  }

  /**
   * Statement__c ist ein Lookup und keine Master-Detail-Beziehung: die Zeilen
   * erben die Freigabe der Abrechnung nicht mehr. Der Manager braucht darum
   * eigene Share-Zeilen auf den Positionen — sonst sieht er die Abrechnung
   * zwar, aber keine ihrer Zeilen (AC10 / ADR-3). Read genuegt: freigegeben
   * wird die Abrechnung, nicht die Positionen.
   */
  private static void injectLineManagerShares(
    List<Commission_Statement_Line__c> lines,
    List<Commission_Statement__c> statements,
    Model model
  ) {
    if (lines.isEmpty()) {
      return;
    }
    Map<Id, Id> statementToManager = new Map<Id, Id>();
    for (Commission_Statement__c s : statements) {
      User rep = model.reps.get(s.Rep__c);
      if (rep != null && rep.ManagerId != null) {
        statementToManager.put(s.Id, rep.ManagerId);
      }
    }
    if (statementToManager.isEmpty()) {
      return;
    }

    List<Commission_Statement_Line__Share> lineShares = new List<Commission_Statement_Line__Share>();
    for (Commission_Statement_Line__c l : lines) {
      Id managerId = statementToManager.get(l.Statement__c);
      if (managerId != null) {
        lineShares.add(
          new Commission_Statement_Line__Share(
            ParentId = l.Id,
            UserOrGroupId = managerId,
            AccessLevel = 'Read',
            RowCause = 'Manual'
          )
        );
      }
    }
    if (!lineShares.isEmpty()) {
      // Neuberechnung ersetzt Zeilen per delete+insert; eine bereits existente
      // Zeile darf einen Lauf nicht abbrechen lassen
      Database.insert(lineShares, false);
    }
  }

  // ------------------------------------------------------------------ //
  //  Helpers                                                             //
  // ------------------------------------------------------------------ //

  private static Commission_Statement__c findStatement(Id statementId) {
    List<Commission_Statement__c> found = [
      SELECT
        Id,
        Rep__c,
        Period_Month__c,
        Status__c,
        Approved_By__c,
        Approved_Date__c
      FROM Commission_Statement__c
      WHERE Id = :statementId
      LIMIT 1
    ];
    return found.isEmpty() ? null : found[0];
  }

  private static Decimal pctFor(Model model, Id dealId, Id repId) {
    Map<Id, Decimal> byRep = model.pctByDealRep.get(dealId);
    return byRep == null ? null : byRep.get(repId);
  }

  private static String normaliseFamily(String family) {
    return String.isBlank(family) ? STANDARD_FAMILY : family.trim();
  }

  private static String rateKey(Id repId, String family) {
    return repId + '|' + family;
  }

  /** The value written into Commission_Statement__c.Rep_Period_Key__c. */
  private static String periodKey(Id repId, Date monthStart) {
    return repId + '-' + monthStart.year() + '-' + monthStart.month();
  }

  private static String statementKey(Id repId, Date monthStart) {
    return repId + '|' + monthStart.year() + '|' + monthStart.month();
  }

  private static Date quarterStart(Date d) {
    Integer q = quarterNumber(d);
    return Date.newInstance(d.year(), (q - 1) * 3 + 1, 1);
  }

  private static Integer quarterNumber(Date d) {
    return ((d.month() - 1) / 3) + 1;
  }

  private static String teamName(User rep) {
    // Role is not SOQL-queryable in this org (architect measurement) and no
    // user carries a ManagerId either, so Department is the only team-like
    // attribute that exists. Empty falls back so the finance overview always
    // has a group (AC11).
    return (rep != null && String.isNotBlank(rep.Department))
      ? rep.Department
      : 'Ohne Team';
  }

  public class CommissionStatementException extends Exception {
  }
}
