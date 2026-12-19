/**
 * [SCRUM-544] Zustandsautomat der DSGVO-Löschprozess-Felder am Contact
 * (Design §2 + ADR-5 + ADR-7 Rev 2, Build-Spec docs/SCRUM-544-design.md).
 *
 * after insert/update, zwei Transitionen — beide sind von sich aus
 * rekursionssicher (die gesetzten Werte erfüllen die Eintrittsbedingung
 * des zweiten Laufs nicht mehr):
 *
 *  1. Erfassen (AK1+AK2+O-4): wird Loeschanfrage_Datum__c zum ERSTEN Mal
 *     gesetzt (old leer, new gesetzt) und der Status ist noch leer, dann
 *     Status = 'Offen' UND (Rev 2) der aktuelle Consent-Zustand wird
 *     deterministisch in Loeschanfrage_Consent_Vorher__c gesichert
 *     (Log-Derivation wäre brüchig: das Eingangsdatum kann rückdatiert
 *     sein) UND MarketingConsentStatus__c = 'Einwilligung_widerrufen'
 *     (Marketing-Ausschluss sofort, „ab diesem Zeitpunkt"). Das
 *     Consent-Feld gehört SCRUM-531 (ADR-2: wiederverwenden, kein zweites
 *     Feld); der Widerruf wird von MarketingConsentTrigger als Audit-Zeile
 *     (MarketingConsentLog__c) mitgeloggt.
 *
 *  2. Rückzug (AK6+O-4): wechselt der Status auf 'Zurueckgezogen', dann
 *     Rueckzug_Datum__c = today, Rueckzug_Benutzer__c = UserInfo.getUserId()
 *     UND der consent-Restore: MarketingConsentStatus__c = der bei Erfassen
 *     gespeicherte Wert (leer => Feld leeren — KEINE neue Einwilligung,
 *     kein gefälschtes Datum/Quelle), danach Consent_Vorher__c leeren.
 *     Der Restore ist eine System-Änderung: SYSTEM_RESTORE (scoped
 *     Bypass für guardRegrant, ADR-7 — der Guard schützt vor manueller
 *     Wieder-Erteilung ohne neue Evidence; ein DSGVO-Rückzug-Restore ist
 *     kein Repeat-Grant) + SYSTEM_CHANGE (Log-Zeile = 'Automatisch') um die
 *     DML, beide in finally zurückgesetzt. Der 531-Trigger loggt den
 *     Wechsel in MarketingConsentLog__c.
 *     Der Zeit-Wächter (Rückzug nur vor Fristende) liegt als
 *     Validierungsregel Loeschanfrage_RueckzugNurVorFrist VOR der DML —
 *     nach Fristende erreicht der Trigger nie eine Zurueckgezogen-Transition
 *     (Restoration läuft damit immer VOR der Anonymisierung).
 *
 * FLS-Hinweis (Haus-Befund SCRUM-505/449): Trigger-DML läuft im
 * handelnden Benutzer-FLS-Modus. Der Erfasser braucht Edit-FLS auf
 * Loeschanfrage_Status__c, Rueckzug_*, Consent_Vorher__c
 * (-> SCRUM544_Loeschanfrage_Write) UND MarketingConsentStatus__c
 * (-> SCRUM531-PS für das Consent-Feld) sowie Create auf
 * MarketingConsentLog__c (Audit-Insert des 531-Triggers).
 *
 * Keine PII wird hier geschrieben oder geloggt (AK5) — Consent-Status ist
 * ein Buchungswert, keine Personenbezeichnung. Bulkified: ein Pass über
 * Trigger.new, je Pfad EIN update am Ende — kein SOQL/DML im Loop.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
public without sharing class ContactLoeschanfrageHandler {

    public static final String ST_OFFEN = 'Offen';
    public static final String ST_ZURUECKGEZOGEN = 'Zurueckgezogen';
    public static final String CONSENT_WIDERRUFEN = 'Einwilligung_widerrufen';

    public static void handleAfter(List<Contact> newRecords, Map<Id, Contact> oldMap) {
        // Erfassen-Pfad: ohne System-Flags (Widerruf-Logzeile = 'Manuell',
        // wie im merge-Stand — der Guard wird durch einen Widerruf nie
        // angerichtet, er blockiert nur die Rückkehr auf 'erteilt').
        List<Contact> toUpdate = new List<Contact>();
        // Rückzug-Pfad: Restore-DML unter SYSTEM_RESTORE/SYSTEM_CHANGE.
        List<Contact> rueckzuege = new List<Contact>();

        for (Contact c : newRecords) {
            Contact o = (oldMap == null) ? null : oldMap.get(c.Id);

            // Transition 1 — Erfassen (AK1 + AK2 + O-4-Sicherung)
            Boolean isErfassung = isBlank(o == null ? null : o.Loeschanfrage_Datum__c)
                    && !isBlank(c.Loeschanfrage_Datum__c);
            Boolean needsStatus  = false;
            Boolean needsConsent = false;
            if (isErfassung) {
                needsStatus  = isBlank(c.Loeschanfrage_Status__c);
                needsConsent = (c.MarketingConsentStatus__c != CONSENT_WIDERRUFEN);
            }

            // Transition 2 — Rückzug (AK6 + O-4-Restore)
            Boolean needsWithdrawal = (o != null
                    && o.Loeschanfrage_Status__c != ST_ZURUECKGEZOGEN
                    && c.Loeschanfrage_Status__c == ST_ZURUECKGEZOGEN);

            if (needsStatus || needsConsent || needsWithdrawal) {
                // AFTER-Trigger: Trigger.new ist READ-ONLY (FinalException
                // „Record is read-only", gemessen 2026-12-19) — die Änderung
                // geht als teils Update auf einen frischen sObject.
                Contact upd = new Contact(Id = c.Id);
                String preConsent = null;
                if (needsStatus) {
                    upd.Loeschanfrage_Status__c = ST_OFFEN;               // AK1
                }
                if (isErfassung) {
                    // O-4/ADR-7: Vorzustand Deterministisch sichern — beim
                    // Update der alte Wert, beim Insert der Wert des neuen
                    // Records (vor unserer Widerruf-DML noch unverändert).
                    Contact pre = (o != null) ? o : c;
                    preConsent = pre.MarketingConsentStatus__c;
                    upd.Loeschanfrage_Consent_Vorher__c = preConsent;
                }
                if (needsConsent) {
                    upd.MarketingConsentStatus__c = CONSENT_WIDERRUFEN;   // AK2
                }
                if (needsWithdrawal) {
                    upd.Loeschanfrage_Rueckzug_Datum__c = Date.today();
                    upd.Loeschanfrage_Rueckzug_Benutzer__c = UserInfo.getUserId();
                    // O-4: gespeicherten Zustand wiederherstellen (leer =>
                    // Feld leeren, keine erfundene Einwilligung). Sonderfall
                    // Anfrage+Rueckzug in EINER Transaktion: dann ist das
                    // Speicher-Feld noch nicht befüllt — der Vorzustand ist
                    // der Old-Wert von MarketingConsentStatus__c.
                    upd.MarketingConsentStatus__c = isErfassung
                            ? preConsent
                            : o.Loeschanfrage_Consent_Vorher__c;
                    upd.Loeschanfrage_Consent_Vorher__c = null;
                    rueckzuege.add(upd);
                    continue;
                }
                toUpdate.add(upd);
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        if (!rueckzuege.isEmpty()) {
            MarketingConsentLogHandler.SYSTEM_RESTORE = true;  // ADR-7: Guard-Bypass
            MarketingConsentLogHandler.SYSTEM_CHANGE = true;   // Logzeile 'Automatisch'
            try {
                update rueckzuege;
            } finally {
                MarketingConsentLogHandler.SYSTEM_RESTORE = false;
                MarketingConsentLogHandler.SYSTEM_CHANGE = false;
            }
        }
    }

    private static Boolean isBlank(Object value) {
        return value == null
                || (value instanceof String && ((String) value) == '');
    }
}