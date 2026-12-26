/**
 * [SCRUM-566] Handler für VerbrauchTrigger: Buchungskette + Wiederfehlschlag (AK6).
 */
public without sharing class VerbrauchHandler {

    /** Van-Grenze: Techniker-Only-User darf nur fuer eigene Einsätze verbrauchen. */
    public static void vorInsert(List<Verbrauch__c> neue) {
        if (!LagerBestandService.istNurTechniker()) return;
        Set<Id> einsatzIds = new Set<Id>();
        for (Verbrauch__c v : neue) einsatzIds.add(v.Einsatz__c);
        Map<Id, Id> technikerJeEinsatz = new Map<Id, Id>();
        for (Einsatz__c e : [SELECT Id, Techniker__c FROM Einsatz__c WHERE Id IN :einsatzIds]) {
            technikerJeEinsatz.put(e.Id, e.Techniker__c);
        }
        for (Verbrauch__c v : neue) {
            Id techniker = technikerJeEinsatz.get(v.Einsatz__c);
            if (techniker != null && techniker != UserInfo.getUserId()) {
                v.addError('Techniker duerfen nur fuer eigene Einsätze verbrauchen (Van-Grenze).');
            }
        }
    }

    public static void nachInsert(List<Verbrauch__c> neue) {
        // 1) Buchen: Van-Bestand mindern, Fehlbetrag -> Bestandsdifferenz + Lager-Meldung,
        //    Zahlungspflichtig-Snapshot.
        VerbrauchService.book(neue);

        // 2) AK6 Wiederfehlschlag: gleiches Teil innerhalb 6 Monaten am selben Geraet
        //    -> Meldung an die Serviceleitung.
        List<String> meldungen = VerbrauchService.checkWiederfehlschlag(neue);
        if (!meldungen.isEmpty()) {
            ErsatzteilNotify.sendToPs('SCRUM566_Serviceleitung',
                '[SCRUM-566] Wiederfehlschlag festgestellt', String.join(meldungen, '\n'));
        }
    }
}
