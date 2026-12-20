/**
 * [SCRUM-547] zustandslose Resolve-Funktionen der Sales-Regionsumplanung.
 *
 * House-Muster LeadOwnerDistributionService (SCRUM-487/536): diese Klasse
 * entscheidet NUR "wer nimmt diesen Kunden, und warum" — kein DML, keine
 * Seiteneffekte. Die Batches (RealignmentPreviewBatch /
 * RealignmentExecutorBatch / RealignmentDeputyCompletionBatch) schreiben.
 *
 * Matching-Semantik ist IDENTISCH zum Live-Mechanismus
 * SalesRegionAssignment__c (ADR-5): Laender-first (wenn gesetzt, exakt wie
 * gespeichert, trim+upper), sonst laengster PLZ-Praefix auf der
 * Account-Postleitzahl (startsWithIgnoreCase). Kein Match -> null: der Kunde
 * bleibt, es gibt keine Zeile.
 *
 * Abwesenheit: Absence__c wird NUR gelesen (SCRUM-457 AC7-Hardrule: deren
 * Komponente schreibt nie einen Owner; diese Klasse schreibt schon gar
 * nichts). Winner-Regel uebernommen aus AbsenceSyncHandler.consider:
 * End__c >= today (Fenster offen bis End__c inklusiv), juengstes End__c
 * gewinnt, Gleichstand -> hoeheres Id als String.
 *
 * Die Absence-Queries laufen mit WITH SYSTEM_MODE (Haus 521/537): das
 * Absence-Schema gehoert SCRUM-457/487 — der Realignment-Runner-User braucht
 * dafuer keine fremde FLS, und das Release-PS dieses Tickets bleibt auf
 * eigene Objekte begrenzt.
 *
 * @author developer-agent
 * @date 2026-12-20
 */
public without sharing class RealignmentService {

    /** Ergebnis der Abwesenheits-Auflösung je User (stateless, bei jedem Lauf neu gelesen). */
    public class AbsenceState {
        public Boolean absent { get; private set; }
        public Id deputyId { get; private set; }
        public Date endDate { get; private set; }

        public AbsenceState(Boolean absent, Id deputyId, Date endDate) {
            this.absent = absent;
            this.deputyId = deputyId;
            this.endDate = endDate;
        }

        // KEIN `static` — Apex erlaubt static nur auf Methoden top-level
        // Typen (Compile-Messung 2026-12-20,validate).
        public AbsenceState none() {
            return new AbsenceState(false, null, null);
        }
    }

    /**
     * Der Ziel-Owner fuer einen Kunden: Land zuerst, dann laengster PLZ-Präfix.
     *
     * @param acc  Account mit BillingCountry/BillingPostalCode (read-only)
     * @param rows die Zuordnungszeilen des Plans (Realignment_Mapping__c)
     * @return User-Id des Ziel-Owner oder null (kein Match — Kunde bleibt)
     */
    public static Id resolveTargetOwner(Account acc, List<Realignment_Mapping__c> rows) {
        if (acc == null || rows == null || rows.isEmpty()) {
            return null;
        }
        // Länder-first (SCRUM-536 Semantik): exakter Match auf den Country-
        // Namen wie gespeichert (trim + upper). Mehrere Zeilen, die dasselbe
        // Land fuer UNEINANDER verschiedene Ziele beanspruchen, sind ein
        // Konfigurationsfehler: die erste Zeile in Id-Reihenfolge gewinnt
        // (deterministisch), der Rest wird nicht angerufen.
        String country = (acc.BillingCountry == null)
            ? null : acc.BillingCountry.trim().toUpperCase();
        if (country != null && country != '') {
            for (Realignment_Mapping__c row : rows) {
                if (row.Countries__c == null || row.Target_Owner__c == null) {
                    continue;
                }
                for (String entry : row.Countries__c.split(',')) {
                    if (entry.trim().toUpperCase() == country) {
                        return row.Target_Owner__c;
                    }
                }
            }
        }
        // PLZ-Fallback: längster Präfix gewinnt ('2' und '21' koexistieren).
        String pc = (acc.BillingPostalCode == null)
            ? null : acc.BillingPostalCode.trim();
        if (pc == null || pc == '') {
            return null;
        }
        Integer bestLen = -1;
        Id bestOwner = null;
        for (Realignment_Mapping__c row : rows) {
            if (row.Postal_Prefixes__c == null || row.Target_Owner__c == null) {
                continue;
            }
            for (String entry : row.Postal_Prefixes__c.split(',')) {
                String prefix = entry.trim();
                if (prefix != '' && pc.startsWithIgnoreCase(prefix)
                    && prefix.length() > bestLen) {
                    bestLen = prefix.length();
                    bestOwner = row.Target_Owner__c;
                }
            }
        }
        return bestOwner;
    }

    /**
     * Abwesenheitsfenster je User in EINER Query (keine SOQL im Loop) mit
     * Winner-Regel wie AbsenceSyncHandler.consider. Nur laufende Fenster
     * (End__c >= today) zaehlen; ein User ohne Zeile ist anwesend.
     *
     * @param userIds die zu pruefenden User-Ids (null/leer -> leere Map)
     * @return Map userId -> AbsenceState (jeder aufgerufenen Id wird ein
     *         Eintrag gegeben; anwesende User bekommen AbsenceState.none())
     */
    public static Map<Id, AbsenceState> loadAbsenceStates(Set<Id> userIds) {
        Map<Id, AbsenceState> result = new Map<Id, AbsenceState>();
        if (userIds == null || userIds.isEmpty()) {
            return result;
        }
        for (Id uid : userIds) {
            // KEIN AbsenceState.none(): Apex erlaubt static-Methoden nur in
            // top-level Typen (Compile-Messung 2026-12-20) — Konstruktor.
            result.put(uid, new AbsenceState(false, null, null));
        }
        // SCRUM-488-Hausbefund: ein mit 'IN :set' gebundener Set-Ausdruck
        // wirft im Test-Kontext 'Variable does not exist: tmpVarN' — der
        // Binder bekommt eine List-Kopie. TODAY() ist in derselben Query
        // nicht zulässig — das Datum wird vorab gebunden.
        List<Id> userIdList = new List<Id>(userIds);
        Date today = Date.today();
        Map<Id, Date> bestEnd = new Map<Id, Date>();
        Map<Id, Id> bestRecId = new Map<Id, Id>();
        Map<Id, Id> bestDeputy = new Map<Id, Id>();
        for (Absence__c rec : [
                SELECT Id, Absent_User__c, Start__c, End__c, Deputy__c
                FROM Absence__c
                WHERE Absent_User__c IN :userIdList AND End__c >= :today
                WITH SYSTEM_MODE]) {
            Id user = rec.Absent_User__c;
            Id previous = bestRecId.get(user);
            if (previous == null
                || rec.End__c > bestEnd.get(user)
                || (rec.End__c == bestEnd.get(user)
                    && String.valueOf(rec.Id) > String.valueOf(previous))) {
                bestRecId.put(user, rec.Id);
                bestEnd.put(user, rec.End__c);
                bestDeputy.put(user, rec.Deputy__c);
            }
        }
        for (Id user : bestRecId.keySet()) {
            result.put(user,
                new AbsenceState(true, bestDeputy.get(user), bestEnd.get(user)));
        }
        return result;
    }

    // ---------------------------------------------------------------------
    // Benachrichtigungs-Texte (rein, SOQL-frei — Haus CampaignOverBudget-
    // Notifier.buildMessage / SCRUM428CaseConfirmation). Je Owner EIN-E-Mail
    // mit Liste; der Betreff traegt die Plan-Nr., damit mehrere Planungen
    // nicht verwechselt werden.
    // ---------------------------------------------------------------------

    public static String lossSubject(String planName) {
        return 'Regionsumplanung ' + planName + ': Kunden, die Sie abgeben';
    }

    public static String gainSubject(String planName) {
        return 'Regionsumplanung ' + planName + ': Kunden, die Sie erhalten';
    }

    /**
     * Verlust-/Gewinn-Body. @param lines je Zeile 'Kundenname — offene Deals:
     * Name (Betrag); Name (Betrag)' oder 'keine offenen Deals'.
     */
    public static String buildListBody(String planName, String headline,
                                       List<String> lines) {
        String body = 'Guten Tag,\n\n' + headline + '\n\n';
        if (lines == null || lines.isEmpty()) {
            body += '(keine Einträge)\n';
        } else {
            for (String line : lines) {
                body += '• ' + line + '\n';
            }
        }
        body += '\nDetails und Traceability finden Sie in der Sales-Regionsumplanung '
            + planName + ' (Objekt „Betroffener Kunde“).\n\n'
            + 'Mit freundlichen Grüßen\nIhr Salesforce-System';
        return body;
    }

    /** Eine Zeile der Kunden-Liste: Name + offene Deals mit Beträgen. */
    public static String buildCustomerLine(String accountName,
                                           List<String> dealLines) {
        String deals = (dealLines == null || dealLines.isEmpty())
            ? 'keine offenen Deals'
            : String.join(dealLines, ', ');
        return accountName + ' — offene Deals: ' + deals;
    }

    /** Ein Deal als 'Name (Betrag)' — Amount null zählt als 0. */
    public static String buildDealLine(String name, Decimal amount) {
        Decimal safe = (amount == null) ? 0 : amount;
        return name + ' (' + safe.toPlainString() + ' €)';
    }
}