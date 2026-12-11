/**
 * [SCRUM-527] ForecastQuarterlyController — Read-side + Override fuer die LWC
 * forecastQuarterly (ADR-7).
 *
 * with sharing: alle Queries laufen im USER-MODE — die Sichtbarkeit kommt aus
 * den Shares (ADR-4): Rep sieht nur eigene Zeilen (Owner), Manager sieht
 * eigene Rollups + Subtree-Zeilen (Shares aufwaerts), Peers sehen nichts.
 * Keine Kettenlogik im Controller.
 *
 * FLS-Wand vor der Query (house SCRUM504): User ohne SCRUM527_Forecast_Read
 * bekommt {status:'NO_ACCESS'} statt einer halbleeren Antwort.
 *
 * Override (AC9/AC10): saveOverride prueft PS + Subtree + Rep-Zeile schnell
 * und mit klarer Meldung; der ForecastLineTrigger ist das serverseitige
 * Backstop (doppelte Pruefung, Design).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public with sharing class ForecastQuarterlyController {

    /** Fachliche Fehler — fuer die LWC unterscheidbar von Systemfehlern. */
    public class OverrideException extends Exception {}

    /** Gelesene Felder — FLS-Pre-Check genau auf diese (house SCRUM504). */
    private static Boolean fieldsAccessible() {
        return Forecast_Line__c.Quarter_Key__c.getDescribe().isAccessible()
            && Forecast_Line__c.Won_Amount__c.getDescribe().isAccessible()
            && Forecast_Line__c.Committed_Amount__c.getDescribe().isAccessible()
            && Forecast_Line__c.Best_Case_Amount__c.getDescribe().isAccessible()
            && Forecast_Line__c.Override_Committed_Amount__c.getDescribe().isAccessible()
            && Forecast_Line__c.Override_Reason__c.getDescribe().isAccessible();
    }

    /**
     * Eigene Zeilen (Rep: eigene; Manager: eigener Rollup + eigene Deal-Zeile
     * ist die SELBE Zeile — eine Zeile je User x Quartal).
     * status: OK | NO_ACCESS.
     */
    @AuraEnabled
    public static Map<String, Object> getOwnForecast() {
        Map<String, Object> out = new Map<String, Object>();
        if (!fieldsAccessible()) {
            out.put('status', 'NO_ACCESS');
            return out;
        }
        // Inline-SOQL statt Database.query: compile-geprüft, keine
        // dynamischen String-Binds (tmpVar1-Klasse, SCRUM-487/488).
        List<Forecast_Line__c> lines = [
                SELECT Id, Subject__c, Subject_Type__c, Quarter_Key__c, Quarter_Year__c,
                       Quarter_Number__c, Won_Amount__c, Committed_Amount__c,
                       Best_Case_Amount__c, Override_Committed_Amount__c,
                       Override_Reason__c, Override_By__c, Override_Date__c, OwnerId
                FROM Forecast_Line__c
                WHERE Subject__c = :UserInfo.getUserId()
                ORDER BY Quarter_Key__c];
        out.put('status', 'OK');
        out.put('lines', lines);
        return out;
    }

    /**
     * Team-Forecast: ALLE Zeilen, auf die der running user Zugriff hat —
     * Sharing filtert automatisch (eigene Zeilen via Owner, Subtree-Zeilen via
     * Shares). Peer-Teams fallen heraus, weil Shares nur aufwaerts gehen.
     * status: OK | NO_ACCESS.
     */
    @AuraEnabled
    public static Map<String, Object> getTeamForecast() {
        Map<String, Object> out = new Map<String, Object>();
        if (!fieldsAccessible()) {
            out.put('status', 'NO_ACCESS');
            return out;
        }
        // Inline-SOQL statt Database.query (tmpVar1-Klasse, SCRUM-487/488).
        List<Forecast_Line__c> lines = [
                SELECT Id, Subject__c, Subject_Type__c, Quarter_Key__c, Quarter_Year__c,
                       Quarter_Number__c, Won_Amount__c, Committed_Amount__c,
                       Best_Case_Amount__c, Override_Committed_Amount__c,
                       Override_Reason__c, Override_By__c, Override_Date__c, OwnerId
                FROM Forecast_Line__c
                ORDER BY Quarter_Key__c, Subject_Type__c];
        out.put('status', 'OK');
        out.put('lines', lines);
        return out;
    }

    /**
     * Manager setzt/ändert den Override einer REP-Zeile in seinem Subtree
     * (AC9/AC10). amount=null darf einen Override löschen (Reason bleibt
     * Pflicht — jede Override-Aktion ist begründet).
     */
    @AuraEnabled
    public static void saveOverride(Id lineId, Decimal amount, String reason) {
        // Manager-Fähigkeit via FLS-Describe (kein PSA-Query — s. Guard
        // .canOverride: PermissionSetAssignment braucht "View Setup and
        // Configuration", die Capability ist hier die präzisere Prüfung).
        if (!ForecastGuard.canOverride()) {
            throw new OverrideException(
                'Nur Manager duerfen Overrides setzen.');
        }
        if (reason == null || reason.trim().length() == 0) {
            throw new OverrideException(
                'Ein Override braucht einen Grund (AC10).');
        }
        List<Forecast_Line__c> found = [
                SELECT Id, Subject__c, Subject_Type__c
                FROM Forecast_Line__c
                WHERE Id = :lineId LIMIT 1];
        if (found.isEmpty()) {
            throw new OverrideException('Zeile nicht gefunden: ' + lineId);
        }
        Forecast_Line__c line = found[0];
        if (line.Subject_Type__c != 'Rep') {
            throw new OverrideException(
                'Overrides sind nur fuer Rep-Zeilen vorgesehen.');
        }
        if (line.Subject__c == UserInfo.getUserId()) {
            throw new OverrideException(
                'Manager koennen ihre eigene Zeile nicht override\'n.');
        }
        if (!ForecastGuard.isUserInSubtreeOf(UserInfo.getUserId(),
                                             line.Subject__c)) {
            throw new OverrideException(
                'Dieser Rep liegt nicht in Ihrem Subtree (AC7).');
        }
        // SCRUM-459-Falle: `line` traegt Subject__c/Subject_Type__c aus der
        // Check-Query als gecachte Felder. `update line` wuerde ALLE gecachten
        // Felder zurueckschreiben — das _Manager-PS hat auf Subject__c aber nur
        // Read-FLS -> "fields being inaccessible"-Wall. Darum ein FRISCHES
        // sObject, das nur die vier Override-Feldern traegt (die einzigen, auf
        // die _Manager Edit-FLS hat). Die gerechneten Betragsfelder sind hier
        // ohnehin nicht gecacht und werden nicht mitgeschrieben.
        update new Forecast_Line__c(
            Id = lineId,
            Override_Committed_Amount__c = amount,
            Override_Reason__c = reason,
            Override_By__c = UserInfo.getUserId(),
            Override_Date__c = System.now()
        );
    }
}