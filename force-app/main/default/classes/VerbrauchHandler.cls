/**
 * [SCRUM-566] Handler für VerbrauchTrigger: Buchungskette + Wiederfehlschlag (AK6).
 */
public without sharing class VerbrauchHandler {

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
