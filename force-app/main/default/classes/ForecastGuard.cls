/**
 * [SCRUM-527] ForecastGuard — transaktions-scopedes Bypass-Flag plus
 * Manager-Ketten-, Subtree- und PermissionSet-Helfer.
 *
 * ADR-5: Snapshot-/Line-Immutabilitaet wird per Trigger + diesem Flag
 * durchgesetzt. Einzige Nutzer des Bypass: der Korrektur-Korridor
 * (ForecastCorrectionService) und die System-Schreibpfade
 * (ForecastRecalcService / ForecastFreezeBatch / ForecastRebuilder).
 *
 * ADR-4: Sharing laeuft nur AUFWAERTS entlang User.ManagerId (Zykusschutz
 * via visited-Set, Max-Tiefe 10). Ein Peer erhaelt von einem Zweig nie eine
 * Share — Peer-Isolation per Konstruktion.
 *
 * without sharing: die Helper werden aus System-Batches und aus User-Mode-
 * Pfaden (Trigger-Guard) aufgerufen und duerfen nicht am Sharing scheitern.
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public without sharing class ForecastGuard {

    /** Transaktions-scoped: true waehrend der einzige erlaubte Schreibpfad
     *  nach dem Freeze (Korrektur) bzw. System-Recompute laeuft. */
    public static Boolean bypass = false;

    /** Maximale Tiefe der Manager-Kette (Design: Zykusschutz). */
    public static final Integer MAX_CHAIN_DEPTH = 10;

    /**
     * Manager-Fähigkeit: Edit auf die Override-Felder einer Rep-Zeile.
     * FLS-Describe-Check statt PSA-Query: PermissionSetAssignment ist nur
     * mit "View Setup and Configuration" abfragbar (Summer '20+), und die
     * Capability "Override editieren" ist genau das, was zu prüfen ist.
     * Wahr nur für Inhaber des SCRUM527_Forecast_Manager-PS (alleiniges
     * Edit-Grant auf Override_Committed_Amount__c).
     */
    public static Boolean canOverride() {
        return Forecast_Line__c.Override_Committed_Amount__c.getDescribe()
                .isUpdateable();
    }

    /**
     * SalesOps-Fähigkeit: Edit auf die Snapshot-Beträge (Korridor nach
     * Freeze). Wahr nur für Inhaber des SCRUM527_SalesOps-PS (alleiniges
     * Edit-Grant auf die Snapshot-Betragsfelder).
     */
    public static Boolean canCorrectFrozen() {
        return Forecast_Snapshot__c.Committed_Effective__c.getDescribe()
                .isUpdateable();
    }

    /**
     * Manager-Kette von userId aufwaerts (exklusive userId selbst).
     * Zykusschutz via visited-Set + MAX_CHAIN_DEPTH. userMap: Id -> User
     * (mindestens Id/ManagerId), 1x je Transaktion geladen — kein SOQL im Weg.
     */
    public static List<Id> ancestorsOf(Id userId, Map<Id, User> userMap) {
        List<Id> result = new List<Id>();
        Set<Id> visited = new Set<Id>{ userId };
        Id current = userId;
        for (Integer depth = 0; depth < MAX_CHAIN_DEPTH; depth++) {
            User u = userMap.get(current);
            if (u == null || u.ManagerId == null) {
                break;
            }
            if (visited.contains(u.ManagerId)) {
                break; // Zyklus — Kette abbrechen statt endlos laufen
            }
            visited.add(u.ManagerId);
            result.add(u.ManagerId);
            current = u.ManagerId;
        }
        return result;
    }

    /**
     * SCRUM-527 Fix#3b (AC11): serialisiert die Manager-Kette in den
     * ';'-getrennten String fuer Forecast_Line__c.Manager_Chain__c
     * (naechster Vorfahre zuerst). User-Ids enthalten kein ';' — kein
     * Escaping noetig. Leere Kette -> null (Feld bleibt leer).
     */
    public static String serializeChain(List<Id> ancestors) {
        if (ancestors == null || ancestors.isEmpty()) {
            return null;
        }
        String result = null;
        for (Id a : ancestors) {
            result = (result == null)
                    ? String.valueOf(a) : result + ';' + String.valueOf(a);
        }
        return result;
    }

    /**
     * Deserialisiert Manager_Chain__c zurueck in die User-Id-Liste
     * (Reihenfolge erhalten). null/leer -> leere Liste.
     */
    public static List<Id> parseChain(String chain) {
        List<Id> result = new List<Id>();
        if (chain == null || chain.length() == 0) {
            return result;
        }
        for (String part : chain.split(';')) {
            if (part.length() > 0) {
                result.add(Id.valueOf(part));
            }
        }
        return result;
    }

    /**
     * Alle User im Subtree von userId (INKLUSIVE userId), ueber die Child-Map
     * (ManagerId -> Kinder), BFS. result.add() liefert false bei Dubletten —
     * das ist der Zykusschutz.
     */
    public static Set<Id> subtreeOf(Id userId, Map<Id, Set<Id>> childMap) {
        Set<Id> result = new Set<Id>{ userId };
        List<Id> queue = new List<Id>{ userId };
        while (!queue.isEmpty()) {
            Id current = queue.remove(0);
            Set<Id> children = childMap.get(current);
            if (children == null) {
                continue;
            }
            for (Id c : children) {
                if (result.add(c)) {
                    queue.add(c);
                }
            }
        }
        return result;
    }

    /** Quartals-Key aus einem Datum: '2026-Q4' (Kalenderquartal —
     *  FiscalYearSettings = Standard-Kalenderjahr, Befund 1 des Designs). */
    public static String quarterKey(Date d) {
        return String.valueOf(d.year()) + '-Q' + String.valueOf(quarterNumber(d));
    }

    /** 1-4 aus einem Datum. */
    public static Integer quarterNumber(Date d) {
        return ((d.month() - 1) / 3) + 1;
    }

    /** Letzter Tag des Quartals (Freeze-Stichtag, AC12). */
    public static Date quarterEnd(Integer year, Integer qn) {
        Integer lastMonth = qn * 3;
        return Date.newInstance(year, lastMonth, Date.daysInMonth(year, lastMonth));
    }

    /** Die 8 Quartale im Scope: aktuelles + naechstes Kalenderjahr. */
    public static List<String> scopeQuarterKeys() {
        Integer y = Date.today().year();
        List<String> keys = new List<String>();
        for (Integer year = y; year <= y + 1; year++) {
            for (Integer q = 1; q <= 4; q++) {
                keys.add(String.valueOf(year) + '-Q' + String.valueOf(q));
            }
        }
        return keys;
    }

    /**
     * Liegt descendantId im Subtree von ancestorId (d. h. ist ancestorId ein
     * Vorfahre von descendantId ueber die ManagerId-Kette)? Wird vom
     * ForecastLineTrigger fuer den Override-Guard gebraucht (AC7: Manager
     * overrides nur im eigenen Subtree).
     *
     * Bis zu MAX_CHAIN_DEPTH Einzel-Queries — akzeptabel, weil dieser Pfad nur
     * User-Mode-Override-Edits nimmt (selten, einzeln); Systemwrites laufen
     * mit bypass und durchlaufen diese Pruefung nie.
     */
    public static Boolean isUserInSubtreeOf(Id ancestorId, Id descendantId) {
        Id current = descendantId;
        Set<Id> visited = new Set<Id>{ descendantId };
        for (Integer depth = 0; depth < MAX_CHAIN_DEPTH; depth++) {
            List<User> found = [SELECT Id, ManagerId FROM User
                                WHERE Id = :current LIMIT 1];
            if (found.isEmpty()) {
                return false;
            }
            Id managerId = found[0].ManagerId;
            if (managerId == null) {
                return false;
            }
            if (managerId == ancestorId) {
                return true;
            }
            if (visited.contains(managerId)) {
                return false; // Zyklus
            }
            visited.add(managerId);
            current = managerId;
        }
        return false;
    }

    /**
     * Payload-Helper fuer den Opportunity-Trigger: sammelt (User, Quartal)-
     * Paare im Map-Format des Recalc-Batches (Quartalsformat yyyy-Qn wie der
     * Service). Der Batch rechnet alle 8 Scope-Quartale je User; die Quartale
     * im Payload sind Dokumentationsnutzen.
     */
    public static void addAffectedPair(Map<Id, Set<String>> pairs,
                                       Id userId, Date closeDate) {
        if (userId == null || closeDate == null) {
            return;
        }
        String qk = String.valueOf(closeDate.year()) + '-Q'
                + String.valueOf(Math.mod(closeDate.month() - 1, 3) + 1);
        if (!pairs.containsKey(userId)) {
            pairs.put(userId, new Set<String>());
        }
        pairs.get(userId).add(qk);
    }

    /** Erstes/letztes Datum des Scope (Aggregations-Fenster der SOQL). */
    public static Date scopeStart() {
        return Date.newInstance(Date.today().year(), 1, 1);
    }

    public static Date scopeEnd() {
        return Date.newInstance(Date.today().year() + 1, 12, 31);
    }

    /** Defensive Konvertierung fuer AggregateResult-Werte
     *  (CALENDAR_YEAR/CALENDAR_QUARTER liefern je nach Kontext Integer oder
     *  Decimal — der Cast darf nicht am Laufzeit-Typ scheitern). */
    @TestVisible
    public static Integer toInteger(Object o) {
        if (o == null) {
            return null;
        }
        if (o instanceof Integer) {
            return (Integer) o;
        }
        if (o instanceof Decimal) {
            return Integer.valueOf((Decimal) o);
        }
        if (o instanceof String) {
            return Integer.valueOf((String) o);
        }
        return null;
    }

    /** Defensive Konvertierung fuer SUM(Amount) (null wenn alle Werte null). */
    @TestVisible
    public static Decimal toDecimal(Object o) {
        if (o == null) {
            return 0;
        }
        if (o instanceof Decimal) {
            return (Decimal) o;
        }
        if (o instanceof Integer) {
            return Decimal.valueOf((Integer) o);
        }
        if (o instanceof String) {
            return Decimal.valueOf((String) o);
        }
        return 0;
    }
}