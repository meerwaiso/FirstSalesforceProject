/**
 * [SCRUM-562] RahmenvertragErneuerungBatch — 90-Tage-Erneuerungserinnerung
 * (Design ADR-10, Haus 555: je Batch eine Klasse, Chunk 50 im Scheduler).
 *
 * Kandidaten: Today >= Ende − Erneuerungserinnerung_Tage__c (Config-Lesestelle,
 * Default 90), Today < Ende,
 * Erneuerungserinnerung_Gesendet_Am__c = null (Dedup-Marker).
 * Wirkung: FeedItem + Mail an Owner und Manager, Marker = now().
 *business-Regel dazu: "An agreement must not simply be renewed if the
 * promised amount was not reached" — die Entscheidung selbst erzwingt
 * das Renewal-Gate im RahmenvertragHandler (ADR-8), dieser Batch ist nur
 * die Erinnerung.
 */
global with sharing class RahmenvertragErneuerungBatch implements Database.Batchable<SObject>, Database.Stateful {

    @testVisible public static Integer chunkCount = 0;
    @testVisible public static Integer noticeCount = 0;

    global Database.QueryLocator start(Database.BatchableContext bc) {
        // NEXT_N_DAYS verlangt ein Integer-Literal (Compiler-Fehler
        // 'Missing INTEGER_LITERAL') — der Config-Wert kommt als
        // gebundenes Cutoff-Datum ins WHERE.
        Integer reminderDays = RahmenvertragVolumeService.renewalReminderDays();
        Date cutoff = Date.today().addDays(reminderDays);
        return Database.getQueryLocator([
            SELECT Id, Name, Kunde__c, OwnerId, Start_Datum__c, Ende_Datum__c,
                   Zugesagtes_Volumen_EUR__c, Erreichtes_Volumen_EUR__c
            FROM Rahmenvertrag__c
            WHERE Ende_Datum__c >= TODAY
              AND Ende_Datum__c <= :cutoff
              AND Erneuerungserinnerung_Gesendet_Am__c = null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        chunkCount++;
        // Locator filtert bereits: Today <= Ende <= Today+90 — jede Scope-Zeile
        // ist Kandidat (Dedup nur ueber den Marker).
        List<Rahmenvertrag__c> candidates = new List<Rahmenvertrag__c>();
        Set<Id> userIds = new Set<Id>();
        for (SObject s : scope) {
            Rahmenvertrag__c v = (Rahmenvertrag__c) s;
            if (v.OwnerId != null) { userIds.add(v.OwnerId); }
            candidates.add(v);
        }
        if (candidates.isEmpty()) { return; }

        Map<Id, Id> userToManager = RahmenvertragVolumeService.resolveManagerIds(userIds);

        List<Rahmenvertrag__c> toUpdate = new List<Rahmenvertrag__c>();
        List<RahmenvertragNotifier.Notice> notices = new List<RahmenvertragNotifier.Notice>();
        for (Rahmenvertrag__c v : candidates) {
            v.Erneuerungserinnerung_Gesendet_Am__c = DateTime.now();
            toUpdate.add(v);
            Decimal zugesagt = (v.Zugesagtes_Volumen_EUR__c == null) ? 0 : v.Zugesagtes_Volumen_EUR__c;
            Decimal erreicht = (v.Erreichtes_Volumen_EUR__c == null) ? 0 : v.Erreichtes_Volumen_EUR__c;
            String line = 'Rahmenvertrag "' + v.Name + '" laeuft am ' + v.Ende_Datum__c.format()
                + ' ab (Zusage: ' + fmt(zugesagt) + ' EUR, erreicht: ' + fmt(erreicht) + ' EUR). '
                + 'Bitte fruehzeitig mit dem Kunden ueber die Erneuerung sprechen — bei verfehlter '
                + 'Zusage entscheidet die Salesleitung (Renewal-Gate) und begruendet.';
            Set<Id> audience = new Set<Id>();
            if (v.OwnerId != null) { audience.add(v.OwnerId); }
            Id mgr = userToManager.get(v.OwnerId);
            if (mgr != null) { audience.add(mgr); }
            for (Id uid : audience) {
                notices.add(new RahmenvertragNotifier.Notice(uid,
                    'Erneuerungserinnerung: ' + v.Name, line));
            }
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
        }
        RahmenvertragNotifier.send(notices);
        noticeCount += notices.size();
    }

    global void finish(Database.BatchableContext bc) { }

    private static String fmt(Decimal d) {
        return (d == null) ? '-' : d.toPlainString();
    }
}
