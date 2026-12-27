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
 *
 * SCRUM-570 (CPU): die Feldvergleiche laufen TYPISIERT auf den Account-
 * Feldern statt über acct.get('<Name>')-Schleifen über Feldnamen-Listen.
 * Gemessen (Log 07LWU00000R5q1e2AB, ac20-Leaf-Phase): 1,23 s CPU auf
 * 20 Invocations — der generische get()-Zugang löst pro Feld einen
 * Describe-Map-Lookup auf; typisierter Zugriff ist direktes Feld
 * (gemessen an SCRUM-529 normalize-Vergleichen: Allokation/Dispatch
 * pro Aufruf). Identische Semantik, Zeile für Zeile erhalten:
 * - Update-Pfad: != auf dem typed Feld ist für String/Date/Boolean
 *   verhaltensgleich zu != auf den get()-Ergebnissen (null-Vergleich
 *   inklusive, Apex-String-Vergleich ist null-sicher).
 * - Insert-Pfad blank-Semantik (isBlankValue, gemessen 2026-12-24):
 *   Checkbox false zählt als blank (Default ist KEINE erfasste
 *   Information, AC6); Text null oder '' zählt als blank; Date zählt
 *   nur null als blank (String.valueOf eines Date-Werts ist nie '').
 */
public with sharing class AccountVisitInfoHandler {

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

    // Update-Vergleich der 4 User-Felder, typisiert (SCRUM-570).
    private static Boolean anyUserFieldChanged(Account acct, Account old) {
        return acct.Besuch_Anmeldung_Erforderlich__c != old.Besuch_Anmeldung_Erforderlich__c
            || acct.Besuch_Anmeldung_Ansprechpartner__c != old.Besuch_Anmeldung_Ansprechpartner__c
            || acct.Besuch_Schutzausruestung_Erforderlich__c != old.Besuch_Schutzausruestung_Erforderlich__c
            || acct.Besuch_Ankunftshinweis__c != old.Besuch_Ankunftshinweis__c;
    }

    // Update-Vergleich der 2 System-Felder, typisiert (SCRUM-570).
    private static Boolean anyAuditFieldChanged(Account acct, Account old) {
        return acct.Besuch_Aenderung_Am__c != old.Besuch_Aenderung_Am__c
            || acct.Besuch_Aenderung_Von__c != old.Besuch_Aenderung_Von__c;
    }

    // Insert-Blank-Prüfung der 4 User-Felder (SCRUM-570, typisiert).
    // Checkbox: false (Default) = blank; Text: null oder '' = blank.
    private static Boolean anyUserFieldNotBlank(Account acct) {
        return !isBlank(acct.Besuch_Anmeldung_Erforderlich__c)
            || !isBlank(acct.Besuch_Anmeldung_Ansprechpartner__c)
            || !isBlank(acct.Besuch_Schutzausruestung_Erforderlich__c)
            || !isBlank(acct.Besuch_Ankunftshinweis__c);
    }

    // Insert-Blank-Prüfung der 2 System-Felder (SCRUM-570, typisiert).
    // Date: nur null = blank; Text: null oder '' = blank.
    private static Boolean anyAuditFieldNotBlank(Account acct) {
        return acct.Besuch_Aenderung_Am__c != null
            || (acct.Besuch_Aenderung_Von__c != null && acct.Besuch_Aenderung_Von__c != '');
    }

    /**
     * Blank-Semantik fuer den INSERT-Pfad, typisiert (SCRUM-570) —
     * inhaltlich identisch zur Legacy isBlankValue(Object):
     * null und leerer Text zaehlen als blank; eine Checkbox mit Default
     * FALSE ist KEINE erfasste Information (gemessen 2026-12-24:
     * acct.get() liefert fuer Checkboxen immer ein Boolean — false
     * duerfe den Nachweis nicht ausloesen, AC6).
     */
    private static Boolean isBlank(Boolean v) {
        return !v;
    }

    private static Boolean isBlank(String v) {
        return v == null || v == '';
    }
}