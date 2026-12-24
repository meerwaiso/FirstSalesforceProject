/**
 * AccountVisitInfoHandler — Trigger-Handler für die Besuchsinformation am
 * Account (SCRUM-560). Before insert/update; Werte direkt auf Trigger.new
 * (kein Extr-DML, Haus-Prinzip 555).
 *
 * Verhalten (Design § Trigger + Handler):
 * 1. inputChanged = Update: mind. eines der 4 User-Felder IsChanged ·
 *    Insert: mind. eines der 4 User-Felder nicht blank.
 * 2. auditTouched = Update: mind. eines der 2 System-Felder IsChanged ·
 *    Insert: mind. eines nicht blank.
 * 3. auditTouched && !inputChanged → addError auf beiden System-Feldern:
 *    der Änderungsnachweis wird systemseitig geführt („niemals manuell“,
 *    auch per API — Haus-449 userEditedRecord-Muster, wie 555).
 * 4. inputChanged → Besuch_Aenderung_Am__c = System.today(),
 *    Besuch_Aenderung_Von__c = UserInfo.getName() (AC3).
 *
 * AC4: nur die 4 Besuchsfelder zählen — jede andere Accountänderung
 * (Name, BillingCity, …) lässt den Nachweis unverändert.
 * AC6: Insert ohne Besuchsfelder → Nachweise bleiben blank.
 *
 * Bulk: eine Schleife, null SOQL, kein DML, keine Collection-Alloc über
 * die Record-Zahl hinaus → bulk-sicher bis 200/10k.
 */
public with sharing class AccountVisitInfoHandler {

    private static final List<String> USER_FIELDS = new List<String>{
        'Besuch_Anmeldung_Erforderlich__c',
        'Besuch_Anmeldung_Ansprechpartner__c',
        'Besuch_Schutzausruestung_Erforderlich__c',
        'Besuch_Ankunftshinweis__c'
    };
    private static final List<String> AUDIT_FIELDS = new List<String>{
        'Besuch_Aenderung_Am__c',
        'Besuch_Aenderung_Von__c'
    };
    private static final String GUARD_MESSAGE =
        'Besuchsinformation: Der Änderungsnachweis wird systemseitig geführt '
        + 'und kann nicht manuell geändert werden.';

    public static void handle(List<Account> newAccounts,
                              Map<Id, Account> oldMap) {
        String userName = null; // lazy: nur bei Bedarf evaluiert
        for (Account acct : newAccounts) {
            Account old = (oldMap != null) ? oldMap.get(acct.Id) : null;

            Boolean inputChanged;
            Boolean auditTouched;
            if (old == null) {
                // Insert: Nachweis nur wenn überhaupt Besuchsinformation
                // mit angelegt wird (AC6: leer → Nachweis bleibt leer).
                inputChanged = anyUserFieldNotBlank(acct);
                auditTouched = anyAuditFieldNotBlank(acct);
            } else {
                inputChanged = anyUserFieldChanged(acct, old);
                auditTouched = anyAuditFieldChanged(acct, old);
            }

            if (auditTouched && !inputChanged) {
                // Guard: manueller Nachweis-Edit ohne Input-Änderung.
                acct.Besuch_Aenderung_Am__c.addError(GUARD_MESSAGE);
                acct.Besuch_Aenderung_Von__c.addError(GUARD_MESSAGE);
                continue;
            }

            if (inputChanged) {
                if (userName == null) {
                    userName = UserInfo.getName();
                }
                acct.Besuch_Aenderung_Am__c = System.today();
                acct.Besuch_Aenderung_Von__c = userName;
            }
        }
    }

    private static Boolean anyUserFieldChanged(Account acct, Account old) {
        for (String f : USER_FIELDS) {
            if (acct.get(f) != old.get(f)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean anyAuditFieldChanged(Account acct, Account old) {
        for (String f : AUDIT_FIELDS) {
            if (acct.get(f) != old.get(f)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean anyUserFieldNotBlank(Account acct) {
        for (String f : USER_FIELDS) {
            if (!isBlankValue(acct.get(f))) {
                return true;
            }
        }
        return false;
    }

    private static Boolean anyAuditFieldNotBlank(Account acct) {
        for (String f : AUDIT_FIELDS) {
            if (!isBlankValue(acct.get(f))) {
                return true;
            }
        }
        return false;
    }

    /**
     * Blank-Semantik fuer den INSERT-Pfad: null und leerer Text zaehlen als
     * blank; eine Checkbox mit Default FALSE ist NICHT erfasste Information
     * (gemessen 2026-12-24: acct.get() liefert fuer Checkboxen immer ein
     * Boolean — false duerfe den Nachweis nicht ausloesen, AC6).
     */
    private static Boolean isBlankValue(Object v) {
        if (v == null) {
            return true;
        }
        if (v instanceof Boolean) {
            return !((Boolean) v);
        }
        return String.valueOf(v) == '';
    }
}