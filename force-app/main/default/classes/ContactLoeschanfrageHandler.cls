/**
 * [SCRUM-544] Zustandsautomat der DSGVO-Löschprozess-Felder am Contact
 * (Design §2 + ADR-5, Build-Spec docs/SCRUM-544-design.md).
 *
 * after insert/update, zwei Transitionen — beide sind von sich aus
 * rekursionssicher (die gesetzten Werte erfüllen die Eintrittsbedingung
 * des zweiten Laufs nicht mehr):
 *
 *  1. Erfassen (AK1+AK2): wird Loeschanfrage_Datum__c zum ERSTEN Mal
 *     gesetzt (old leer, new gesetzt) und der Status ist noch leer, dann
 *     Status = 'Offen' UND MarketingConsentStatus__c =
 *     'Einwilligung_widerrufen' (Marketing-Ausschluss sofort, „ab diesem
 *     Zeitpunkt"). Das Consent-Feld gehört SCRUM-531 (ADR-2: wiederverwenden,
 *     kein zweites Feld); der Widerruf wird von MarketingConsentTrigger als
 *     Audit-Zeile (MarketingConsentLog__c) mitgeloggt.
 *
 *  2. Rückzug (AK6): wechselt der Status auf 'Zurueckgezogen', dann
 *     Rueckzug_Datum__c = today, Rueckzug_Benutzer__c = UserInfo.getUserId().
 *     Der Zeit-Wächter (Rückzug nur vor Fristende) liegt als
 *     Validierungsregel Loeschanfrage_RueckzugNurVorFrist VOR der DML —
 *     nach Fristende erreicht der Trigger nie eine Zurueckgezogen-Transition.
 *     O-4 (Consent-Restore beim Rückzug) ist NICHT implementiert: die
 *     User-Entscheidung steht aus, und guardRegrant (SCRUM-531) verbietet
 *     die Rückkehr auf 'Einwilligung_erteilt' ohne neues Date+Source —
 *     siehe docs/SCRUM-544-notizen.md.
 *
 * FLS-Hinweis (Haus-Befund SCRUM-505/449): Trigger-DML läuft im
 * handelnden Benutzer-FLS-Modus. Der Erfasser braucht Edit-FLS auf
 * Loeschanfrage_Status__c, Rueckzug_* UND MarketingConsentStatus__c
 * (-> SCRUM544_Loeschanfrage_Write + SCRUM531-PS für das Consent-Feld)
 * sowie Create auf MarketingConsentLog__c (Audit-Insert des 531-Triggers).
 *
 * Keine PII wird hier geschrieben oder geloggt (AK5). Bulkified: ein
 * Pass über Trigger.new, EIN update am Ende — kein SOQL/DML im Loop.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
public without sharing class ContactLoeschanfrageHandler {

    public static final String ST_OFFEN = 'Offen';
    public static final String ST_ZURUECKGEZOGEN = 'Zurueckgezogen';
    public static final String CONSENT_WIDERRUFEN = 'Einwilligung_widerrufen';

    public static void handleAfter(List<Contact> newRecords, Map<Id, Contact> oldMap) {
        List<Contact> toUpdate = new List<Contact>();

        for (Contact c : newRecords) {
            Contact o = (oldMap == null) ? null : oldMap.get(c.Id);
            Boolean changed = false;

            // Transition 1 — Erfassen (AK1 + AK2)
            if (isBlank(o == null ? null : o.Loeschanfrage_Datum__c)
                    && !isBlank(c.Loeschanfrage_Datum__c)) {
                if (isBlank(c.Loeschanfrage_Status__c)) {
                    c.Loeschanfrage_Status__c = ST_OFFEN;          // AK1
                    changed = true;
                }
                if (c.MarketingConsentStatus__c != CONSENT_WIDERRUFEN) {
                    c.MarketingConsentStatus__c = CONSENT_WIDERRUFEN; // AK2
                    changed = true;
                }
            }

            // Transition 2 — Rückzug (AK6)
            if (o != null
                    && o.Loeschanfrage_Status__c != ST_ZURUECKGEZOGEN
                    && c.Loeschanfrage_Status__c == ST_ZURUECKGEZOGEN) {
                c.Loeschanfrage_Rueckzug_Datum__c = Date.today();
                c.Loeschanfrage_Rueckzug_Benutzer__c = UserInfo.getUserId();
                changed = true;
            }

            if (changed) {
                toUpdate.add(c);
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private static Boolean isBlank(Object value) {
        return value == null
                || (value instanceof String && ((String) value) == '');
    }
}