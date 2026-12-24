/**
 * [SCRUM-555] ReferenzErneuerungBatch — AC2: abgelaufene Zustimmung ⇒ der
 * Kontoinhaber wird aufgefordert, den Kunden erneut zu fragen und
 * Gueltig-bis zu erneuern; bis dahin ist der Kunde nicht anfragbar (Guard
 * G2 im Service). Einmaligkeit je Kandidat ueber das Merkmal
 * Zustimmung_Erneuerung_Notify_Am__c (Haus-550-Notify-Pattern); Reset bei
 * Erneuerung ueber AccountReferenzTrigger.
 * Chunk 50 via Scheduler. CRON ist Laufzeit, keine Metadata.
 */
global with sharing class ReferenzErneuerungBatch implements Database.Batchable<SObject>, Database.Stateful {

    @testVisible public static Integer chunkCount = 0;
    @testVisible public static Integer mailCount = 0;

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, OwnerId, Zustimmung_Gueltig_Bis__c
            FROM Account
            WHERE Ist_Referenzkunde__c = true
              AND Zustimmung_Gueltig_Bis__c < TODAY
              AND Zustimmung_Erneuerung_Notify_Am__c = null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        chunkCount++;
        if (scope.isEmpty()) { return; }

        List<Account> toUpdate = new List<Account>();
        List<ReferenzanfrageService.MailPayload> mails =
                new List<ReferenzanfrageService.MailPayload>();
        Date today = Date.today();

        for (SObject s : scope) {
            Account a = (Account) s;
            a.Zustimmung_Erneuerung_Notify_Am__c = today;   // Einmal-Gate setzen
            toUpdate.add(a);
            if (a.OwnerId != null) {
                mails.add(new ReferenzanfrageService.MailPayload(a.OwnerId,
                    'Referenz-Zustimmung abgelaufen: ' + a.Name,
                    'Die Referenzzustimmung fuer &quot;' + a.Name + '&quot; ist am '
                    + a.Zustimmung_Gueltig_Bis__c + ' abgelaufen. Der Kunde ist bis zur '
                    + 'Erneuerung nicht anfragbar.\n\nBitte den Kunden erneut fragen und das '
                    + 'Gueltig-bis-Datum erneuern (Account-Feld &quot;Zustimmung gueltig bis&quot;).'));
            }
        }

        if (!toUpdate.isEmpty()) {
            // System-Modus + Flag: Account-Trigger blockiert Systemfelder
            // sonst als User-Edit (Mechanismus-Schreibpfad, Haus 509 RB-4)
            ReferenzanfrageService.beginSystemWrite();
            try {
                Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
            } finally {
                ReferenzanfrageService.endSystemWrite();
            }
        }
        // ADR-8: Batch-Pfad mailt INLINE
        ReferenzanfrageNotify.sendAll(mails);
        mailCount += mails.size();
    }

    global void finish(Database.BatchableContext bc) { }
}