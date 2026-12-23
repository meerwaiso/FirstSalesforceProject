/**
 * [SCRUM-555] AccountReferenzTrigger — Account: Erstmarkierungs-Default und
 * Pflege-Guards fuer die 13 Referenz-Felder.
 *
 * Guards (Design § AccountReferenzTrigger):
 * - Erstmarkierung false→true ohne Gueltig-bis → Default heute+365 (AC1).
 * - Referenz-Feld-Aenderung nur durch Kontoinhaber oder Teamleitungs-PS-Inhaber.
 * - System-Felder (Anker-Liste, Haus 449 userEditedRecord) nur durch
 *   Mechanismus-Schreibpfade (ReferenzanfrageService.systemWriteActive-Flag;
 *   Handler/Batch setzen das Flag um ihr DML herum).
 * - Erneuerung (Gueltig-bis >= heute) resetzt das Erneuerungs-Hinweis-Merkmal
 *   in Trigger.new (kein Extr-DML).
 */
trigger AccountReferenzTrigger on Account (before insert, before update) {

    // Pflege-Guard: nur Kontoinhaber/Vertriebsleitung (TL-PS) — Design
    List<String> ownerOnlyFields = new List<String>{
        'Ist_Referenzkunde__c', 'Referenzart__c',
        'Ansprechpartner_Name__c', 'Ansprechpartner_Telefon__c', 'Ansprechpartner_Email__c',
        'Zustimmung_Gueltig_Bis__c', 'Widerruf_Am__c'
    };
    // System-Felder (explizite Anker-Liste, Haus 449): User-Edit → addError
    List<String> systemFields = new List<String>{
        'Letzte_Referenznutzung_Am__c', 'Letzte_Referenznutzung_Opportunity__c',
        'Referenz_Nutzungsschluessel__c', 'Referenz_Nutzungen_Quartal__c',
        'Zustimmung_Erneuerung_Notify_Am__c', 'Noch_nicht_angefragt__c'
    };

    Boolean systemWrite = ReferenzanfrageService.isSystemWriteActive();

    // TL-PS-Halter nur einmal lazy laden — nur wenn ein Guard ueberhaupt
    // noetig wird (eine SOQL je Transaktion, Cache im Service)
    Set<Id> tlHolders = null;

    for (Account a : Trigger.new) {
        Account old = (Trigger.isUpdate) ? Trigger.oldMap.get(a.Id) : null;

        if (Trigger.isInsert) {
            // Erstmarkierungs-Default (AC1): heute+365, kein Extr-DML
            if (a.Ist_Referenzkunde__c && a.Zustimmung_Gueltig_Bis__c == null) {
                a.Zustimmung_Gueltig_Bis__c = Date.today().addDays(
                    ReferenzanfrageService.CONSENT_VALIDITY_DAYS);
            }
            continue;
        }

        // --- update ---
        Boolean touchedOwnerOnly = false;
        for (String f : ownerOnlyFields) {
            if (a.get(f) != old.get(f)) { touchedOwnerOnly = true; break; }
        }
        Boolean touchedSystem = false;
        for (String f : systemFields) {
            if (a.get(f) != old.get(f)) { touchedSystem = true; break; }
        }

        if (!systemWrite && (touchedOwnerOnly || touchedSystem)) {
            if (touchedOwnerOnly) {
                Boolean isOwner = (a.OwnerId == UserInfo.getUserId());
                if (!isOwner) {
                    if (tlHolders == null) {
                        tlHolders = ReferenzanfrageService.teamLeadHolders();
                    }
                    if (!tlHolders.contains(UserInfo.getUserId())) {
                        a.addError('Referenz-Daten darf nur der Kontoinhaber oder die '
                            + 'Vertriebsleitung pflegen (SCRUM-555).');
                        continue;
                    }
                }
            }
            if (touchedSystem) {
                a.addError('Referenz-Nutzungsdaten sind systemgepflegt (SCRUM-555).');
                continue;
            }
        }

        // Erstmarkierungs-Default auch auf UPDATE (AC1): false->true ohne
        // Gueltig-bis -> heute+365 (gleiche Regel wie der INSERT-Zweig;
        // gemessen im Test ac1_erstmarkierungSetztGueltigBis365).
        if (a.Ist_Referenzkunde__c && !old.Ist_Referenzkunde__c
                && a.Zustimmung_Gueltig_Bis__c == null) {
            a.Zustimmung_Gueltig_Bis__c = Date.today().addDays(
                ReferenzanfrageService.CONSENT_VALIDITY_DAYS);
        }

        // Erneuerung: Gueltig-bis auf Wert >= heute → Hinweis-Merkmal zurueck
        // (Einmal-je-Ablauf-Gate des Erneuerungs-Batches; kein Extr-DML)
        if (a.Zustimmung_Gueltig_Bis__c != old.Zustimmung_Gueltig_Bis__c
                && a.Zustimmung_Gueltig_Bis__c != null
                && a.Zustimmung_Gueltig_Bis__c >= Date.today()) {
            a.Zustimmung_Erneuerung_Notify_Am__c = null;
        }
    }
}