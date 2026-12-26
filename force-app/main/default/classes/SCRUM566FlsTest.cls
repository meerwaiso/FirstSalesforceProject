/**
 * [SCRUM-566] FLS-Test — Negative/Positive Zugriffs-Proben (Haus-Pattern
 * SCRUM547RealignmentFlsTest / Lektion 430/470/515, alle gemessen):
 *   - Negativa NUR über getDescribe().isAccessible()/isUpdateable()-READS
 *     INNERHALB System.runAs, asserted OUTSIDE any try. KEINE
 *     try/catch-SELECT- oder DML-write-Probes.
 *   - PRECONDITION: OWD Private, Standard-User-Profil hat keinen Zugriff auf
 *     die 566-Objekte — Objektebene selbst ist Teil der Negativa.
 *   - MIXED_DML: User-+PSA-Insert (Setup-DML) zuerst im Systemkontext.
 *
 * Geprüfte Zusagen (gemessen aus den deployten PS-Metadaten, 2026-12-26):
 *   Einstandspreis__c: read nur für Lager (+edit), Serviceleitung (read-only),
 *     System; HIDDEN für Techniker, Disposition, Service (D2).
 *   Wert__c (Lagerbestand): read für Lager/Serviceleitung/System;
 *     HIDDEN für Techniker/Disposition/Service.
 *   Techniker: Ersatzteil-Stammdaten read-only (edit=false), Letzte_Bewegung
 *     edit=true (Trigger-Rollup, Lektion 436/437/505).
 */
@isTest
private class SCRUM566FlsTest {

    // ---- Probe-Helfer: läuft INNHERHALB runAs, liefert nur Booleans -------
    private class Probe {
        Boolean teilObjektAccessible;
        Boolean einstandspreisAccessible;
        Boolean einstandspreisUpdatable;
        Boolean wertAccessible;
        Boolean geraetetypenAccessible;
        Boolean geraetetypenUpdatable;
        Boolean letzteBewegungUpdatable;
        Boolean lagerbestandObjektAccessible;
        Boolean reservierungObjektAccessible;
        Boolean inventurObjektAccessible;
    }

    private static Probe probeFor(User u) {
        Probe p = new Probe();
        System.runAs(u) {
            // Objekt-Ebene
            Schema.SObjectType teilType = Schema.getGlobalDescribe().get('Ersatzteil__c');
            p.teilObjektAccessible = teilType != null
                ? teilType.getDescribe().isAccessible() : false;
            Schema.SObjectType lbType = Schema.getGlobalDescribe().get('Lagerbestand__c');
            p.lagerbestandObjektAccessible = lbType != null
                ? lbType.getDescribe().isAccessible() : false;
            Schema.SObjectType resType = Schema.getGlobalDescribe().get('Reservierung__c');
            p.reservierungObjektAccessible = resType != null
                ? resType.getDescribe().isAccessible() : false;
            Schema.SObjectType invType = Schema.getGlobalDescribe().get('Inventur__c');
            p.inventurObjektAccessible = invType != null
                ? invType.getDescribe().isAccessible() : false;

            // Feld-Ebene (nur wenn Objekt zugänglich — sonst wäre die
            // Feld-Describe-Aussage meaningless)
            if (p.teilObjektAccessible) {
                Schema.SObjectField ep = teilType.getDescribe()
                    .fields.getMap().get('Einstandspreis__c');
                p.einstandspreisAccessible = ep != null
                    ? ep.getDescribe().isAccessible() : false;
                p.einstandspreisUpdatable = ep != null
                    ? ep.getDescribe().isUpdateable() : false;
                Schema.SObjectField gt = teilType.getDescribe()
                    .fields.getMap().get('Geraetetypen__c');
                p.geraetetypenAccessible = gt != null
                    ? gt.getDescribe().isAccessible() : false;
                p.geraetetypenUpdatable = gt != null
                    ? gt.getDescribe().isUpdateable() : false;
                Schema.SObjectField lb = teilType.getDescribe()
                    .fields.getMap().get('Letzte_Bewegung__c');
                p.letzteBewegungUpdatable = lb != null
                    ? lb.getDescribe().isUpdateable() : false;
            }
            if (p.lagerbestandObjektAccessible) {
                Schema.SObjectField wf = lbType.getDescribe()
                    .fields.getMap().get('Wert__c');
                p.wertAccessible = wf != null
                    ? wf.getDescribe().isAccessible() : false;
            }
        }
        return p;
    }

    // ---- Negativa 1: OHNE PS — Objekte unsichtbar (OWD Private) -----------
    @isTest
    static void fls_ohnePs_objekteUnsichtbar() {
        User blank = SCRUM566TestFixtures.mkUser('fls0', new List<String>{});
        Probe p = probeFor(blank);
        System.assertEquals(false, p.teilObjektAccessible,
            'OHNE 566-PS: Ersatzteil__c muss unzugänglich sein (OWD Private, kein Profil-Zugriff)');
        System.assertEquals(false, p.lagerbestandObjektAccessible,
            'OHNE 566-PS: Lagerbestand__c muss unzugänglich sein');
        System.assertEquals(false, p.reservierungObjektAccessible,
            'OHNE 566-PS: Reservierung__c muss unzugänglich sein');
        System.assertEquals(false, p.inventurObjektAccessible,
            'OHNE 566-PS: Inventur__c muss unzugänglich sein');
    }

    // ---- Negativa 2: Techniker/Disposition/Service sehen Preis NICHT (D2) -
    @isTest
    static void fls_preisVerstecktTechnikerDispositionService() {
        // Setup-DML (User+PSA) zuerst, Systemkontext — Haus-MIXED-DML-Regel.
        User tech = SCRUM566TestFixtures.mkUser('flsT', new List<String>{'SCRUM566_Techniker'});
        User disp = SCRUM566TestFixtures.mkUser('flsD', new List<String>{'SCRUM566_Disposition'});
        User svc = SCRUM566TestFixtures.mkUser('flsS', new List<String>{'SCRUM566_Service'});

        Probe pt = probeFor(tech);
        System.assertEquals(true, pt.teilObjektAccessible,
            'Techniker: Objekt Ersatzteil__c sichtbar (Bestand einsehbar)');
        System.assertEquals(false, pt.einstandspreisAccessible,
            'Techniker: Einstandspreis__c darf NICHT sichtbar sein (D2)');
        System.assertEquals(false, pt.wertAccessible,
            'Techniker: Lagerwert (Wert__c) darf NICHT sichtbar sein (D2)');
        System.assertEquals(true, pt.geraetetypenAccessible,
            'Techniker: Geraetetypen__c sichtbar (Stammdaten lesen)');
        System.assertEquals(false, pt.geraetetypenUpdatable,
            'Techniker: Ersatzteil-Stammdaten read-only (edit=false)');
        System.assertEquals(true, pt.letzteBewegungUpdatable,
            'Techniker: Letzte_Bewegung__c editierbar (Trigger-Rollup im User-Kontext, 436/437/505)');
        System.assertEquals(true, pt.reservierungObjektAccessible,
            'Techniker: Reservierung__c sichtbar (eigene Reservierungen)');

        Probe pd = probeFor(disp);
        System.assertEquals(true, pd.teilObjektAccessible,
            'Disposition: Objekt Ersatzteil__c sichtbar');
        System.assertEquals(false, pd.einstandspreisAccessible,
            'Disposition: Einstandspreis__c darf NICHT sichtbar sein (D2)');
        System.assertEquals(false, pd.wertAccessible,
            'Disposition: Lagerwert darf NICHT sichtbar sein (D2)');

        Probe ps = probeFor(svc);
        System.assertEquals(true, ps.teilObjektAccessible,
            'Service: Objekt Ersatzteil__c sichtbar (Teileverfügbarkeit prüfen)');
        System.assertEquals(false, ps.einstandspreisAccessible,
            'Service: Einstandspreis__c darf NICHT sichtbar sein — "see whether parts are there, but not what they cost us"');
        System.assertEquals(false, ps.wertAccessible,
            'Service: Lagerwert darf NICHT sichtbar sein');
    }

    // ---- Positive: Lager + Serviceleitung sehen Preis; SL read-only -------
    @isTest
    static void fls_preisSichtbarLagerUndServiceleitung() {
        User lager = SCRUM566TestFixtures.mkUser('flsL', new List<String>{'SCRUM566_Lager'});
        User sl = SCRUM566TestFixtures.mkUser('flsSL', new List<String>{'SCRUM566_Serviceleitung'});

        Probe pl = probeFor(lager);
        System.assertEquals(true, pl.einstandspreisAccessible,
            'Lager: Einstandspreis__c muss sichtbar sein');
        System.assertEquals(true, pl.einstandspreisUpdatable,
            'Lager: Einstandspreis__c muss editierbar sein (Pflege Stammdaten)');
        System.assertEquals(true, pl.wertAccessible,
            'Lager: Lagerwert (Wert__c) muss sichtbar sein');
        System.assertEquals(true, pl.geraetetypenUpdatable,
            'Lager: Ersatzteil-Stammdaten editierbar');

        Probe ps = probeFor(sl);
        System.assertEquals(true, ps.einstandspreisAccessible,
            'Serviceleitung: Einstandspreis__c muss sichtbar sein');
        System.assertEquals(false, ps.einstandspreisUpdatable,
            'Serviceleitung: Preis read-only (sichtbar, nicht pflegbar)');
        System.assertEquals(true, ps.wertAccessible,
            'Serviceleitung: Lagerwert muss sichtbar sein');
        System.assertEquals(true, ps.inventurObjektAccessible,
            'Serviceleitung: Inventur sichtbar (Bestätigung)');
    }
}
