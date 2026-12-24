/**
 * [SCRUM-562] RahmenvertragRiskBatch — Midpoint-Warnung (Design ADR-10/11,
 * Haus 555 ReferenzEscalationBatch: je Batch eine Klasse, Chunk 50 via
 * Database.executeBatch(batch, 50) im Scheduler; CRON = LAUFZEIT).
 *
 * Kandidaten: laufender Vertrag (Start <= heute <= Ende), heute >=
 * Vertragsmitte, Erreichtes < Schwelle * Zugesagt (Schwelle aus
 * WarnConfig-Config-Lesestelle, Default 40 % — Spec v2 Nutzer 24.12.),
 * Risikowarnung_Gesendet_Am__c = null (Dedup-Marker).
 * Wirkung: FeedItem + Mail an Owner und Manager (Aufloesung wie ADR-8:
 * Mapping → ManagerId → Fallback Owner-only), Marker = now().
 * Marker-Reset bei Zusage-Erhoehung erfolgt im Vertrag-Handler (ADR-10).
 */
global with sharing class RahmenvertragRiskBatch implements Database.Batchable<SObject>, Database.Stateful {

    @testVisible public static Integer chunkCount = 0;
    @testVisible public static Integer noticeCount = 0;

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, Kunde__c, OwnerId, Start_Datum__c, Ende_Datum__c,
                   Zugesagtes_Volumen_EUR__c, Erreichtes_Volumen_EUR__c
            FROM Rahmenvertrag__c
            WHERE Start_Datum__c <= TODAY
              AND Ende_Datum__c >= TODAY
              AND Risikowarnung_Gesendet_Am__c = null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        chunkCount++;
        Date today = System.today();
        List<Rahmenvertrag__c> candidates = new List<Rahmenvertrag__c>();
        Set<Id> userIds = new Set<Id>();
        for (SObject s : scope) {
            Rahmenvertrag__c v = (Rahmenvertrag__c) s;
            if (v.OwnerId != null) { userIds.add(v.OwnerId); }
            // Mitte = Start + (Ende - Start) / 2 (Ganzzahltage)
            Integer totalDays = v.Start_Datum__c.daysBetween(v.Ende_Datum__c);
            Date mitte = v.Start_Datum__c.addDays(Integer.valueOf(totalDays / 2));
            Decimal zugesagt = (v.Zugesagtes_Volumen_EUR__c == null) ? 0 : v.Zugesagtes_Volumen_EUR__c;
            Decimal erreicht = (v.Erreichtes_Volumen_EUR__c == null) ? 0 : v.Erreichtes_Volumen_EUR__c;
            if (today >= mitte && erreicht < RahmenvertragVolumeService.atRiskFraction() * zugesagt) {
                candidates.add(v);
            }
        }
        if (candidates.isEmpty()) { return; }

        // Eine Aufloesungs-SOQL je Chunk (Maps statt Schleifen-SOQL, Haus 555).
        Map<Id, Id> userToManager = RahmenvertragVolumeService.resolveManagerIds(userIds);

        List<Rahmenvertrag__c> toUpdate = new List<Rahmenvertrag__c>();
        List<RahmenvertragNotifier.Notice> notices = new List<RahmenvertragNotifier.Notice>();
        for (Rahmenvertrag__c v : candidates) {
            v.Risikowarnung_Gesendet_Am__c = DateTime.now();
            toUpdate.add(v);
            String line = 'Rahmenvertrag "' + v.Name + '" (Kunde: ' + (v.Kunde__c != null ? v.Kunde__c : '-')
                + '): zur Vertragsmitte (' + v.Start_Datum__c.format() + ' – ' + v.Ende_Datum__c.format()
                + ') sind erst ' + fmt(erreichtOf(v)) + ' EUR von ' + fmt(v.Zugesagtes_Volumen_EUR__c)
                + ' EUR zugesagtem Volumen erreicht (< ' + (RahmenvertragVolumeService.atRiskFraction() * 100).toPlainString()
                + '% der Zusage). Bitte Kläre den Stand mit dem Kunden.';
            Set<Id> audience = new Set<Id>();
            if (v.OwnerId != null) { audience.add(v.OwnerId); }
            Id mgr = userToManager.get(v.OwnerId);
            if (mgr != null) { audience.add(mgr); }
            for (Id uid : audience) {
                notices.add(new RahmenvertragNotifier.Notice(uid,
                    'Rahmenvertrag-Warning: ' + v.Name + ' liegt hinter der Zusage', line));
            }
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
        }
        RahmenvertragNotifier.send(notices);
        noticeCount += notices.size();
    }

    global void finish(Database.BatchableContext bc) { }

    private static Decimal erreichtOf(Rahmenvertrag__c v) {
        return (v.Erreichtes_Volumen_EUR__c == null) ? 0 : v.Erreichtes_Volumen_EUR__c;
    }

    private static String fmt(Decimal d) {
        return (d == null) ? '-' : d.toPlainString();
    }
}
