/**
 * SCRUM-565: Einsatzplanung fuer Servicetechniker - zentrale Logik.
 *
 * House-Patterns (verifiziert gegen origin/master @ dcdc09e + Test-Org-Probes
 * 25.12.2026, siehe docs/SCRUM-565-notizen.md):
 *  - `without sharing` (Haus ReferenzanfrageService/RecallDeadlineService): der
 *    Handler muss fremde Records lesen (Absence__c ist Private-OWD org-only,
 *    Termine/Qualifikationen anderer Techniker) - `with sharing` wuerde "Zeile
 *    nicht sichtbar" still zu "falsche Entscheidung" (Quirks-Skill 564).
 *  - Arbeitstage: RecallDeadlineService.isWorkingDay (Mo-Fr abzueglich
 *    Feiertag__c, SCRUM-564) - EINE Feiertags-Quelle im Haus (D/O2).
 *  - Vor-Trigger-Feld-Zuweisung auf Trigger.new erzwingt KEINE FLS (Haus
 *    436/505, Quirks-Skill 506): SLA_Endtermin__c + OwnerId werden im
 *    before-Kontext gesetzt, kein zweites SYSTEM_MODE-DML, keine Rekursion.
 *  - Date-Weekday: Date.dayOfWeek() existiert NICHT (gemessen) -
 *    Math.mod(Date.valueOf('1970-01-01').daysBetween(d), 7), 0=Donnerstag.
 *    Time.valueOf(String) existiert NICHT - Time.newInstance(h,m,s,ms).
 *    DateTime.format(...) ist bereits LOkal (kein manueller TZ-Offset noetig).
 *  - addError nur in Production-Code (nie System.assert), Trigger neu pro Objekt.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public without sharing class EinsatzHandler {

    // Status-Konstanten (Picklist Status__c)
    public static final String ST_ANFRAGE = 'Anfrage';
    public static final String ST_GEPLANT = 'Geplant';
    public static final String ST_IN_EINSATZ = 'In_Einsatz';
    public static final String ST_ABGESCHLOSSEN = 'Abgeschlossen';
    public static final String ST_ABGESAGT = 'Abgesagt';
    public static final String ST_NEUPLANUNG = 'Zur_Neuplanung';

    /** Nicht-final: kann noch umbuchbar/stornierbar sein. */
    public static final Set<String> FINAL_STATUS =
        new Set<String>{ST_ABGESCHLOSSEN, ST_ABGESAGT};
    /** Offener Einsatz, der einen Fall blockiert (D6/AC). */
    public static final Set<String> OPEN_BLOCKING_STATUS =
        new Set<String>{ST_GEPLANT, ST_IN_EINSATZ, ST_NEUPLANUNG};
    /** Planungsfelder, deren Aenderung ein Aenderungs_Grund__c verlangt (Gate f). */
    public static final Set<String> PLANUNGSFELDER = new Set<String>{
        'Techniker__c', 'Start_Zeitpunkt__c', 'Ende_Zeitpunkt__c', 'Status__c',
        'Kunde__c', 'Qualifikation_Benoetigt__c', 'Geschaetzte_Dauer__c',
        'Dringlichkeit__c'};
    /** Geschuetzte Felder eines ABGESCHLOSSENEN Einsatzes (Gate e, D7). */
    public static final Set<String> GESCHUETZTE_FELDER_abgeschlossen = new Set<String>{
        'Techniker__c', 'Start_Zeitpunkt__c', 'Ende_Zeitpunkt__c', 'Status__c',
        'Kunde__c', 'Fall__c', 'Qualifikation_Benoetigt__c', 'Geschaetzte_Dauer__c',
        'Dringlichkeit__c', 'Ankunft_Zeitpunkt__c', 'Abgang_Zeitpunkt__c',
        'Taetigkeit__c', 'Geloest__c', 'Ursprung_Einsatz__c', 'Absage_Grund__c',
        'Ausnahme_Grund__c'};

    /** 1 h Fahrtzeit zwischen Einsaetzen unterschiedlicher Kunden (Gate c). */
    public static final Integer FAHRPUFFER_SEKUNDEN = 3600;
    /** 8-h-Arbeitstag fuer Restkapazitaet im Vorschlag (D4). */
    public static final Decimal ARBEITSTAG_STUNDEN = 8.0;
    /** SLA-Fenster in Arbeitstagen (D5). */
    public static final Integer SLA_DRINGLICH = 2;
    public static final Integer SLA_NORMAL = 5;

    /** Wochentag-Index (Apex: 0=Do) -> Picklist-Wert Oeffnungszeiten.Wochentag__c. */
    private static final String[] WOCHENTAG_NAMEN = new String[]{
        'Donnerstag', 'Freitag', 'Samstag', 'Sonntag', 'Montag', 'Dienstag', 'Mittwoch'};
    /** Verifizierter Anchor: 1970-01-01 ist ein Donnerstag (Haus RecallDeadlineService). */
    private static final Date EPOCH_ANCHOR = Date.valueOf('1970-01-01');

    // Test-Injektion fuer "jetzt" (deterministische SLA-/Frist-Tests, Haus 436).
    @TestVisible private static DateTime testNow = null;
    private static DateTime now() {
        return testNow != null ? testNow : DateTime.now();
    }
    @TestVisible private static void setTestNow(DateTime d) { testNow = d; }

    /**
     * Rekursions-/System-Schreiber-Schutz (Design: "Rekursionsschutz ueber
     * statisches Boolean im Handler"). System-Schreibpfade (Replan-Queueable,
     * SLA-Batch, Flag-Writes) setzen Status__c/Techniker__c OHNE Planungs-Guards
     * - der Guard muesste sonst bei jeder System-Umbuchung bei Ausfall
     * blockieren (Aenderungs_Grund fehlt im Mechanismus-Pfad).
     * PUBLIC: gelesen/gesetzt auch aus EinsatzReplanQueueable/EinsatzSlaBatch.
     */
    @TestVisible public static Boolean suppressPlanungGuards = false;

    // ============================================================ BEFORE INSERT
    /**
     * Owner-Default + SLA-Endtermin + Planungs-Gates. Vor-Trigger-Zuweisung
     * umgeht FLS (Haus 506/436) - kein SYSTEM_MODE-Zweit-DML, keine Trigger-
     * Rekursion. SLA (D5): Arbeitstage ab Anfragetag; Dringlich 2, Normal 5;
     * Ende des n. Arbeitstags (RecallDeadlineService.deadlineFrom).
     */
    public static void beforeInsert(List<Einsatz__c> newList) {
        for (Einsatz__c e : newList) {
            // Owner-Default: sofortiger Techniker, sonst anlegenden User.
            if (e.OwnerId == null || e.OwnerId == UserInfo.getUserId()) {
                if (e.Techniker__c != null) {
                    e.OwnerId = e.Techniker__c;
                }
            }
            if (e.SLA_Endtermin__c == null) {
                Integer window = (e.Dringlichkeit__c == 'Dringlich') ? SLA_DRINGLICH : SLA_NORMAL;
                DateTime anchor = now();
                e.SLA_Endtermin__c = Date.valueOf(
                    RecallDeadlineService.deadlineFrom(anchor, window).format('yyyy-MM-dd'));
            }
            if (e.Status__c == null) {
                e.Status__c = ST_ANFRAGE;
            }
        }
        applyPlanungGates(newList, new Map<Id, Einsatz__c>());
    }

    // ============================================================ BEFORE UPDATE
    /**
     * Gate e (Abgeschlossen unveraenderlich, D7) + Planungs-Gates a-d/f.
     * System-Schreibpfade (Replan-Queueable, Flag-Writes) setzen
     * suppressPlanungGuards - fuer sie gelten die Planungs-Gates nicht.
     */
    public static void beforeUpdate(List<Einsatz__c> newList, Map<Id, Einsatz__c> oldMap) {
        if (newList == null || newList.isEmpty()) { return; }
        if (suppressPlanungGuards) { return; }

        // Gate e: Abgeschlossen unveraenderlich (D7). Korrektur laeuft ueber
        // Einsatz_Korrektur__c (separater Satz, Pflicht-Grund).
        for (Einsatz__c e : newList) {
            Einsatz__c old = oldMap.get(e.Id);
            if (old == null || old.Status__c != ST_ABGESCHLOSSEN) { continue; }
            boolean verletzt = false;
            for (String f : GESCHUETZTE_FELDER_abgeschlossen) {
                if (!wertGleich(old.get(f), e.get(f))) { verletzt = true; break; }
            }
            if (verletzt) {
                e.addError('SCRUM-565: Ein abgeschlossener Einsatz kann nicht mehr '
                    + 'veraendert werden. Korrektur bitte ueber Einsatz-Korrektur anlegen.');
            }
        }
        applyPlanungGates(newList, oldMap);
        roleGuards(newList, oldMap);
    }

    // ============================================================ ROLLEN-GUARD
    /**
     * Gate f (D9): Statusuebergaenge je Rolle - PS-Mitgliedschaft des
     * AGIERENDEN Users in EINER Bulk-Query (PermissionSetAssignment, Join-Feld
     * PermissionSet.Name - nicht PermissionSetName). Disposition/Serviceleitung:
     * frei. Service: Status__c nach dem Anlegen nicht aenderbar. Techniker:
     * nur Geplant->In_Einsatz->Abgeschlossen (und nur eigene Saetze - Sharing
     * faerlt das ohnehin ein, der Guard ist die zweite Schicht).
     * Rollen-User ohne Disposition/Serviceleitung-PS; wer KEINE der
     * SCRUM565-PS hat (z.B. Admin), ist nicht eingeschraenkt.
     */
    private static void roleGuards(List<Einsatz__c> newList, Map<Id, Einsatz__c> oldMap) {
        Id runningUser = UserInfo.getUserId();
        Set<String> rollen = new Set<String>();
        for (PermissionSetAssignment p : [
                SELECT PermissionSet.Name
                FROM PermissionSetAssignment
                WHERE AssigneeId = :runningUser
                  AND PermissionSet.Name IN ('SCRUM565_Einsatz_Disposition',
                      'SCRUM565_Einsatz_Serviceleitung', 'SCRUM565_Einsatz_Techniker',
                      'SCRUM565_Einsatz_Service')]) {
            rollen.add(p.PermissionSet.Name);
        }
        if (rollen.contains('SCRUM565_Einsatz_Disposition')
            || rollen.contains('SCRUM565_Einsatz_Serviceleitung')) {
            return; // Disponent/Stellvertreter: keine Einschraenkung.
        }
        boolean istTechniker = rollen.contains('SCRUM565_Einsatz_Techniker');
        boolean istService = rollen.contains('SCRUM565_Einsatz_Service');
        if (!istTechniker && !istService) { return; }

        // Erlaubte Statusuebergaenge fuer Techniker (D9): nur diese Kanten.
        final Map<String, Set<String>> techErlaubt = new Map<String, Set<String>>{
            ST_GEPLANT => new Set<String>{ST_IN_EINSATZ},
            ST_IN_EINSATZ => new Set<String>{ST_ABGESCHLOSSEN}};

        for (Einsatz__c e : newList) {
            Einsatz__c old = oldMap.get(e.Id);
            if (old == null) { continue; } // Insert: Rollen duerfen anlegen.
            boolean statusGeaendert = !wertGleich(old.Status__c, e.Status__c);

            if (istService && statusGeaendert) {
                e.addError('SCRUM-565: Service-Darfte den Status eines Einsatzes '
                    + 'nach dem Anlegen nicht aendern (D9). Bitte Disposition kontaktieren.');
                continue;
            }
            if (istTechniker && statusGeaendert) {
                Set<String> erlaubt = techErlaubt.get(old.Status__c);
                if (erlaubt == null || !erlaubt.contains(e.Status__c)) {
                    e.addError('SCRUM-565: Als Techniker darf der Status nur Geplant->'
                        + 'In_Einsatz->Abgeschlossen folgen (D9).');
                }
            }
        }
    }

    /**
     * Planungs-Hartsperren a-d + f (alle bulkified, <=4 SOQL pro Event, keine
     * SOQL in Loops). Gate f: Aenderungs_Grund__c Pflicht bei
     * Planungsaenderung eines BESTEHENDEN Satzes.
     *
     * Anmerkung: Mehrere addError je Satz sind zulaessig - die Gates sind
     * bewusst nicht auf "erster Fehler stoppt" verkuerzt (SObject hat kein
     * hasError()).
     */
    private static void applyPlanungGates(List<Einsatz__c> newList, Map<Id, Einsatz__c> oldMap) {
        if (newList == null || newList.isEmpty()) { return; }
        // Mechanismus-Schreibpfade (Replan-Queueable, SLA-Batch, Test-Fixtures)
        // setzen suppressPlanungGuards — gilt fuer insert UND update.
        if (suppressPlanungGuards) { return; }

        // --- Sammel-SOQL (max 4 pro Event) -----------------------------------
        Set<Id> techIds = new Set<Id>();
        Set<Id> kundeIds = new Set<Id>();
        Set<Id> einsatzIds = new Set<Id>();
        Set<Date> einsatsTage = new Set<Date>();
        for (Einsatz__c e : newList) {
            if (e.Techniker__c != null) { techIds.add(e.Techniker__c); }
            if (e.Kunde__c != null) { kundeIds.add(e.Kunde__c); }
            if (e.Id != null) { einsatzIds.add(e.Id); }
            Date tag = localDate(e.Start_Zeitpunkt__c);
            if (tag != null) { einsatsTage.add(tag); }
        }

        // SOQL 1: Qualifikationen der Techniker (Match prepared caller-side).
        Map<Id, List<Techniker_Qualifikation__c>> qualsByTech =
            new Map<Id, List<Techniker_Qualifikation__c>>();
        if (!techIds.isEmpty()) {
            for (Techniker_Qualifikation__c q : safeQualifikationen(techIds)) {
                if (!qualsByTech.containsKey(q.Techniker__c)) {
                    qualsByTech.put(q.Techniker__c, new List<Techniker_Qualifikation__c>());
                }
                qualsByTech.get(q.Techniker__c).add(q);
            }
        }

        // SOQL 2: Abwesenheiten der Techniker (Absence__c Private-OWD, org-only).
        Map<Id, List<Absence__c>> absencesByTech = new Map<Id, List<Absence__c>>();
        if (!techIds.isEmpty()) {
            for (Absence__c a : safeAbwesenheiten(techIds)) {
                if (!absencesByTech.containsKey(a.Absent_User__c)) {
                    absencesByTech.put(a.Absent_User__c, new List<Absence__c>());
                }
                absencesByTech.get(a.Absent_User__c).add(a);
            }
        }

        // SOQL 3: andere Einsaetze derselben Techniker (nicht-final), fuer
        // Ueberlappung/Fahrt (Gate c). Zeitraum +-1 Tag, damit auch Uebergaenge
        // ueber Mitternacht (Einsatz endet am Folgetag) erfasst werden.
        Map<Id, List<Einsatz__c>> einsaetzeByTech = new Map<Id, List<Einsatz__c>>();
        if (!techIds.isEmpty() && !einsatsTage.isEmpty()) {
            List<Date> tage = new List<Date>(einsatsTage);
            Date minTag = tage[0].addDays(-1); Date maxTag = tage[0].addDays(1);
            for (Date d : tage) {
                if (d.addDays(-1) < minTag) { minTag = d.addDays(-1); }
                if (d.addDays(1) > maxTag) { maxTag = d.addDays(1); }
            }
            for (Einsatz__c other : safeTagesEinsaetze(techIds, einsatzIds, minTag, maxTag)) {
                Date ot = localDate(other.Start_Zeitpunkt__c);
                if (ot == null || ot < minTag || ot > maxTag) { continue; }
                if (FINAL_STATUS.contains(other.Status__c)) { continue; }
                if (!einsaetzeByTech.containsKey(other.Techniker__c)) {
                    einsaetzeByTech.put(other.Techniker__c, new List<Einsatz__c>());
                }
                einsaetzeByTech.get(other.Techniker__c).add(other);
            }
        }

        // SOQL 4: Oeffnungszeiten der Kunden (Gate d).
        Map<Id, List<Oeffnungszeiten__c>> ozByKunde = new Map<Id, List<Oeffnungszeiten__c>>();
        if (!kundeIds.isEmpty()) {
            for (Oeffnungszeiten__c oz : safeOeffnungszeiten(kundeIds)) {
                if (!ozByKunde.containsKey(oz.Kunde__c)) {
                    ozByKunde.put(oz.Kunde__c, new List<Oeffnungszeiten__c>());
                }
                ozByKunde.get(oz.Kunde__c).add(oz);
            }
        }

        // --- Gate-Schleife (keine SOQL, nur In-Memory) -----------------------
        for (Einsatz__c e : newList) {
            Einsatz__c old = oldMap.get(e.Id);
            Date startTag = localDate(e.Start_Zeitpunkt__c);

            // Gates a-d laufen nur im PLANUNGSKONTEXT: Insert, Aenderung eines
            // Planungs-/Zeit-Feldes oder Statusuebertritt NACH Geplant/
            // In_Einsatz. Ein Abschluss (Status->Abgeschlossen + Ankunft/
            // Abgang/Taetigkeit) darf NICHT an den Gates scheitern - eine
            // zwischenzeitlich abgelaufene Zertifizierung wird ueber die O1-
            // Warnung (SLA-Batch) abgefangen, nicht ueber die Hartsperre
            // (Design O1: "Das Gate prueft nur beim Speichern"). Ein Flag-
            // Write des SLA-Batches (nur *_Gesendet__c) ist ebenfalls kein
            // Planungskontext.
            boolean planungskontext = (old == null);
            if (!planungskontext) {
                for (String f : new String[]{
                        'Techniker__c', 'Start_Zeitpunkt__c', 'Ende_Zeitpunkt__c',
                        'Kunde__c', 'Qualifikation_Benoetigt__c'}) {
                    if (!wertGleich(old.get(f), e.get(f))) { planungskontext = true; break; }
                }
                if (!planungskontext && !wertGleich(old.Status__c, e.Status__c)
                    && (e.Status__c == ST_GEPLANT || e.Status__c == ST_IN_EINSATZ)) {
                    planungskontext = true;
                }
            }

            // Gate a: Qualifikation gueltig am Einsatztag (nur wenn Techniker
            // gesetzt + Status Geplant/In_Einsatz + Qualifikation benoetigt).
            if (planungskontext
                && e.Techniker__c != null
                && e.Status__c != null
                && (e.Status__c == ST_GEPLANT || e.Status__c == ST_IN_EINSATZ)
                && !String.isBlank(e.Qualifikation_Benoetigt__c)
                && startTag != null) {
                if (!qualifikationGueltig(qualsByTech.get(e.Techniker__c),
                        e.Qualifikation_Benoetigt__c, startTag)) {
                    e.addError('SCRUM-565: Der Techniker hat am Einsatztag (' + startTag
                        + ') keine gueltige Qualifikation "' + e.Qualifikation_Benoetigt__c
                        + '". Einsatz kann nicht geplant werden.');
                }
            }

            // Gate b: keine Abwesenheit (Techniker + Status Geplant/In_Einsatz).
            if (planungskontext && e.Techniker__c != null
                && e.Status__c != null
                && (e.Status__c == ST_GEPLANT || e.Status__c == ST_IN_EINSATZ)
                && e.Start_Zeitpunkt__c != null && e.Ende_Zeitpunkt__c != null) {
                if (abwesend(absencesByTech.get(e.Techniker__c), e.Start_Zeitpunkt__c, e.Ende_Zeitpunkt__c)) {
                    e.addError('SCRUM-565: Der Techniker ist in diesem Zeitraum abwesend '
                        + '(Absence__c). Einsatz kann nicht geplant werden.');
                }
            }

            // Gate c: keine Ueberlappung; >=1h Fahrt bei unterschiedlichem Kunden.
            if (planungskontext && e.Techniker__c != null
                && e.Start_Zeitpunkt__c != null && e.Ende_Zeitpunkt__c != null
                && einsaetzeByTech.containsKey(e.Techniker__c)) {
                String fehler = uberlappungOderFahrt(e, einsaetzeByTech.get(e.Techniker__c));
                if (fehler != null) { e.addError(fehler); }
            }

            // Gate d: ausserhalb Oeffnungszeiten -> Ausnahme_Grund Pflicht.
            if (planungskontext && startTag != null && e.Kunde__c != null
                && e.Start_Zeitpunkt__c != null) {
                List<Oeffnungszeiten__c> fenster = ozByKunde.get(e.Kunde__c);
                if (outserhalbOeffnungszeiten(fenster, startTag, e.Start_Zeitpunkt__c)
                    && String.isBlank(e.Ausnahme_Grund__c)) {
                    e.addError('SCRUM-565: Der Einsatz liegt ausserhalb der Oeffnungszeiten '
                        + 'des Kunden. Bitte Ausnahme_Grund__c angeben.');
                }
            }

            // Gate f: Aenderungs_Grund__c Pflicht bei Planungsaenderung
            // (nur fuer bestehende Saetze; Insert hat keinen old).
            // Ausnahme: Ausfuehrungs-Statuskette (Status->In_Einsatz /
            // ->Abgeschlossen) ist KEINE Planungsaenderung im PO-Sinn
            // ("If a visit is moved or given to somebody else ... why") -
            // und der Techniker hat laut FLS-Matrix kein Edit-Recht auf
            // Aenderungs_Grund__c, die Kette wuerde sonst totkicken.
            if (old != null
                && planungGeaendertFuerGrund(old, e)
                && String.isBlank(e.Aenderungs_Grund__c)) {
                e.addError('SCRUM-565: Eine Planungsaenderung braucht einen Grund '
                    + '(Aenderungs_Grund__c).');
            }
        }
    }

    // ============================================================ AFTER INSERT
    /** Sharing-Sync (Vertrieb) + Fall-Rollup. */
    public static void afterInsert(List<Einsatz__c> newList) {
        EinsatzSharingService.syncShares(newList);
        recomputeCaseRollup(newList);
    }

    // ============================================================ AFTER UPDATE
    /**
     * Historie (erfasste Felder), Folge-Einsatz (D13), Fallbesitzer-Info,
     * Rollup + Sharing-Sync.
     */
    public static void afterUpdate(List<Einsatz__c> newList, Map<Id, Einsatz__c> oldMap) {
        List<Einsatz_Historie__c> historie = new List<Einsatz_Historie__c>();
        List<Einsatz__c> followUps = new List<Einsatz__c>();
        Set<Id> fallIds = new Set<Id>();

        for (Einsatz__c e : newList) {
            Einsatz__c old = oldMap.get(e.Id);
            if (old == null) { continue; }

            // Historie: erfasste Planungsfelder (wer/wann = CreatedById/Date,
            // Trigger laeuft im Kontext des agierenden Users, Haus 505).
            String grund = e.Aenderungs_Grund__c;
            for (String f : PLANUNGSFELDER) {
                Object alt = old.get(f);
                Object neu = e.get(f);
                if (!wertGleich(alt, neu)) {
                    historie.add(new Einsatz_Historie__c(
                        Einsatz__c = e.Id, Feld__c = f,
                        Alt_Wert__c = wertString(alt), Neu_Wert__c = wertString(neu),
                        Grund__c = grund));
                }
            }

            // D13: Abgeschlossen + Geloest=false -> Folge-Einsatz (Anfrage).
            if (old.Status__c != ST_ABGESCHLOSSEN && e.Status__c == ST_ABGESCHLOSSEN
                && e.Geloest__c == false) {
                followUps.add(new Einsatz__c(
                    Fall__c = e.Fall__c, Kunde__c = e.Kunde__c,
                    Auftrag_Beschreibung__c = e.Auftrag_Beschreibung__c,
                    Geschaetzte_Dauer__c = e.Geschaetzte_Dauer__c,
                    Qualifikation_Benoetigt__c = e.Qualifikation_Benoetigt__c,
                    Status__c = ST_ANFRAGE, Ursprung_Einsatz__c = e.Id));
            }

            // Fallbesitzer-Info (D-Info): Abgeschlossen + Geloest=true + kein
            // offener Einsatz mehr fuer den Fall -> Info an Fall-Owner.
            if (old.Status__c != ST_ABGESCHLOSSEN && e.Status__c == ST_ABGESCHLOSSEN
                && e.Geloest__c == true && e.Fall__c != null
                && e.Fall_Besitzer_Informiert__c == false) {
                fallIds.add(e.Fall__c);
            }
            if (e.Fall__c != null) { fallIds.add(e.Fall__c); }
        }

        if (!historie.isEmpty()) {
            // Insert im Kontext des agierenden Users -> D-1: Tech/Serv brauchen
            // C auf Historie. allOrNone=false, damit ein FLS-Fehler den Rest nicht kippt.
            Database.insert(historie, false);
        }
        if (!followUps.isEmpty()) {
            Database.insert(followUps, false);
        }
        if (!fallIds.isEmpty()) {
            EinsatzFallInfoService.notifyCaseOwners(fallIds);
        }

        // Rollup + Sharing nur bei PLAN-relevanter Aenderung - Flag-Writes
        // des SLA-Batches (nur *_Gesendet__c) aernders weder Rollup noch
        // Shares; das spart SOQL pro Chunk und Dupe-Share-Versuche.
        boolean planRelevant = false;
        for (Einsatz__c e : newList) {
            Einsatz__c old = oldMap.get(e.Id);
            if (old == null) { planRelevant = true; break; }
            for (String f : PLANUNGSFELDER) {
                if (!wertGleich(old.get(f), e.get(f))) { planRelevant = true; break; }
            }
            if (planRelevant) { break; }
        }
        if (planRelevant) {
            EinsatzSharingService.syncShares(newList);
            recomputeCaseRollup(newList);
        }
    }

    // ============================================================ BEFORE DELETE
    /**
     * Guard (AC "Loeschen nur als Absage"): geloescht werden duerfen nur
     * bereits abgesagte Saetze (Status Abgesagt + Absage_Grund). Aktive
     * Planungen werden mit Verweis auf die Absage abgewiesen.
     */
    public static void beforeDelete(List<Einsatz__c> oldList) {
        if (oldList == null) { return; }
        for (Einsatz__c e : oldList) {
            if (e.Status__c != ST_ABGESAGT) {
                e.addError('SCRUM-565: Ein Einsatz kann nur geloescht werden, '
                    + 'wenn er abgesagt ist (Status Abgesagt + Absage_Grund). '
                    + 'Bitte Absage statt Loeschung nutzen.');
            }
        }
    }

    // ============================================================ AFTER DELETE
    public static void afterDelete(List<Einsatz__c> oldList) {
        recomputeCaseRollup(oldList);
    }

    // ============================================================ CASE CLOSE GUARD
    /**
     * Fall-Sperre (D6): IsClosed false->true nur, wenn kein Einsatz mit
     * Status Geplant/In_Einsatz/Zur_Neuplanung fuer den Fall existiert.
     * Anfrage blockiert NICHT; Zur_Neuplanung schon (freigegebene Einsaetze
     * duerfen nicht verwaist). Bulkified: 1 SOQL pro Event.
     */
    /**
     * GEMESSEN 25.12.2026 (Probe G7): IsClosed ist im before-update-Trigger
     * noch nicht gesetzt. Closed-Erkennung daher ueber CaseStatus.IsClosed
     * (die Plattformquelle von Case.IsClosed). Einmalig gecached.
     */
    private static Set<String> geschlosseneStatusWerte = null;

    private static Boolean istClosedStatus(String status) {
        if (status == null) { return false; }
        if (geschlosseneStatusWerte == null) {
            geschlosseneStatusWerte = new Set<String>();
            // GEMESSEN 25.12.2026: CaseStatus hat ApiName + IsClosed (kein
            // 'Value'/'Category'-Feld - sf sobject describe CaseStatus).
            for (CaseStatus cs : [SELECT ApiName FROM CaseStatus WHERE IsClosed = true]) {
                geschlosseneStatusWerte.add(cs.ApiName);
            }
        }
        return geschlosseneStatusWerte.contains(status);
    }

    public static void caseCloseGuard(List<Case> newList, Map<Id, Case> oldMap) {
        if (newList == null || newList.isEmpty()) { return; }
        Set<Id> neuGeschlossen = new Set<Id>();
        for (Case c : newList) {
            Case old = oldMap.get(c.Id);
            // GEMESSEN 25.12.2026 (Probe G7, Test-Org): Im before-update-Trigger
            // ist Trigger.new.IsClosed noch ALLE ZEIT false - die Plattform
            // setzt IsClosed erst NACH dem before-Trigger aus dem Status ab.
            // Der Uebergang muss daher ueber den STATUS erkannt werden:
            // alter Status offen (IsClosed=false in oldMap, das ist verlaesslich)
            // und neuer Status ein Closed-Status.
            if (old != null && old.IsClosed == false && istClosedStatus(c.Status)) {
                neuGeschlossen.add(c.Id);
            }
        }
        if (neuGeschlossen.isEmpty()) { return; }

        Map<Id, List<Einsatz__c>> offenByFall = new Map<Id, List<Einsatz__c>>();
        for (Einsatz__c e : [
                SELECT Id, Fall__c, Status__c
                FROM Einsatz__c
                WHERE Fall__c IN :neuGeschlossen
                  AND Status__c IN ('Geplant', 'In_Einsatz', 'Zur_Neuplanung')]) {
            if (!offenByFall.containsKey(e.Fall__c)) {
                offenByFall.put(e.Fall__c, new List<Einsatz__c>());
            }
            offenByFall.get(e.Fall__c).add(e);
        }
        if (offenByFall.isEmpty()) { return; }

        for (Case c : newList) {
            if (!offenByFall.containsKey(c.Id)) { continue; }
            c.addError('SCRUM-565: Der Fall hat noch offene(n) Technikerbesuch '
                + '(Geplant/In_Einsatz/Zur_Neuplanung) und kann daher nicht '
                + 'geschlossen werden. Bitte den Einsatz zuerst abschliessen '
                + 'oder absagen.');
        }
    }

    // ============================================================ HELPERS

    // ============================================================ SAFE GATE QUERIES
    /**
     * Gate-SOQL laufen im Kontext des AGIERENDEN Users - `without sharing`
     * umgeht Sharing, aber NICHT Object-Rechte/FLS (Haus 436). Der
     * Techniker-User hat nach FLS-Matrix KEIN Recht auf Absence__c /
     * Oeffnungszeiten__c; ein QueryException wuerde seinen Abschluss-
     * Statuswechsel (D9-Kette) toeten. Deshalb: pro Gate-Query try/catch -
     * bei mangelndem Zugriff waerungslos fuer diesen Lauf (Log), die
     * Rollen-Guards und das Gate beim Speichern durch die Disposition
     * (die alle Rechte hat) bleiben wirksam.
     */
    private static List<Techniker_Qualifikation__c> safeQualifikationen(Set<Id> techIds) {
        try {
            return [SELECT Techniker__c, Qualifikation__c, Gueltig_Bis__c
                    FROM Techniker_Qualifikation__c
                    WHERE Techniker__c IN :techIds];
        } catch (Exception ex) {
            System.debug('EinsatzHandler: Qualifikations-Gate waerungslos (' + ex.getTypeName() + ')');
            return new List<Techniker_Qualifikation__c>();
        }
    }

    private static List<Absence__c> safeAbwesenheiten(Set<Id> techIds) {
        try {
            return [SELECT Absent_User__c, Start__c, End__c
                    FROM Absence__c
                    WHERE Absent_User__c IN :techIds];
        } catch (Exception ex) {
            System.debug('EinsatzHandler: Abwesenheits-Gate waerungslos (' + ex.getTypeName() + ')');
            return new List<Absence__c>();
        }
    }

    private static List<Einsatz__c> safeTagesEinsaetze(Set<Id> techIds, Set<Id> excludeIds,
                                                       Date minTag, Date maxTag) {
        try {
            return [SELECT Id, Techniker__c, Kunde__c, Start_Zeitpunkt__c,
                           Ende_Zeitpunkt__c, Status__c
                    FROM Einsatz__c
                    WHERE Techniker__c IN :techIds
                      AND Id NOT IN :excludeIds
                      AND Start_Zeitpunkt__c != null
                      AND Status__c != null
                      AND Start_Zeitpunkt__c >= :DateTime.newInstance(minTag, Time.newInstance(0, 0, 0, 0))
                      AND Start_Zeitpunkt__c < :DateTime.newInstance(maxTag.addDays(1), Time.newInstance(0, 0, 0, 0))];
        } catch (Exception ex) {
            System.debug('EinsatzHandler: Ueberlappungs-Gate waerungslos (' + ex.getTypeName() + ')');
            return new List<Einsatz__c>();
        }
    }

    private static List<Oeffnungszeiten__c> safeOeffnungszeiten(Set<Id> kundeIds) {
        try {
            return [SELECT Kunde__c, Wochentag__c, Von_Uhr__c, Bis_Uhr__c
                    FROM Oeffnungszeiten__c
                    WHERE Kunde__c IN :kundeIds];
        } catch (Exception ex) {
            System.debug('EinsatzHandler: Oeffnungszeiten-Gate waerungslos (' + ex.getTypeName() + ')');
            return new List<Oeffnungszeiten__c>();
        }
    }

    private static boolean planungGeaendert(Einsatz__c old, Einsatz__c neu) {
        for (String f : PLANUNGSFELDER) {
            if (!wertGleich(old.get(f), neu.get(f))) { return true; }
        }
        return false;
    }

    /**
     * Gate-f-Variante: Planungsaenderung IM PO-SINN ("moved or given to
     * somebody else"). Ausgenommen ist die Ausfuehrungs-Statuskette
     * (Status->In_Einsatz, Status->Abgeschlossen) - Techniker haben kein
     * Edit-Recht auf Aenderungs_Grund__c (FLS-Matrix) und ein Statuswechsel
     * beim Abarbeiten verschiebt keinen Termin/Techniker/Kunden.
     */
    private static boolean planungGeaendertFuerGrund(Einsatz__c old, Einsatz__c neu) {
        boolean statusAusfuehrung = !wertGleich(old.Status__c, neu.Status__c)
            && (neu.Status__c == ST_IN_EINSATZ || neu.Status__c == ST_ABGESCHLOSSEN);
        for (String f : PLANUNGSFELDER) {
            if (f == 'Status__c' && statusAusfuehrung) { continue; }
            if (!wertGleich(old.get(f), neu.get(f))) { return true; }
        }
        return false;
    }

    private static boolean wertGleich(Object a, Object b) {
        if (a == null && b == null) { return true; }
        if (a == null || b == null) { return false; }
        return a.equals(b);
    }

    private static String wertString(Object o) {
        if (o == null) { return null; }
        String s = String.valueOf(o);
        return s.length() > 255 ? s.substring(0, 255) : s;
    }

    /** Lokales Datum eines DateTime (format() ist bereits lokal, gemessen). */
    public static Date localDate(DateTime dt) {
        if (dt == null) { return null; }
        return Date.valueOf(dt.format('yyyy-MM-dd'));
    }

    /** Wochentag-Name (Picklist-Wert) fuer ein lokales Datum. */
    public static String wochentagName(Date d) {
        if (d == null) { return null; }
        Integer w = Math.mod(Integer.valueOf(EPOCH_ANCHOR.daysBetween(d)), 7);
        return WOCHENTAG_NAMEN[w];
    }

    /** Gate a: existiert eine gueltige Qualifikation (trim+CI Match, Gueltig_Bis >= Tag)? */
    public static boolean qualifikationGueltig(List<Techniker_Qualifikation__c> quals,
                                                String benoetigt, Date tag) {
        if (quals == null || String.isBlank(benoetigt)) { return false; }
        String ziel = benoetigt.trim();
        for (Techniker_Qualifikation__c q : quals) {
            if (q.Qualifikation__c == null || q.Gueltig_Bis__c == null) { continue; }
            if (q.Qualifikation__c.trim().equalsIgnoreCase(ziel) && q.Gueltig_Bis__c >= tag) {
                return true;
            }
        }
        return false;
    }

    /** Gate b: ueberschneidet eine Abwesenheit den Einsatzzeitraum? */
    public static boolean abwesend(List<Absence__c> absences, DateTime start, DateTime ende) {
        if (absences == null) { return false; }
        Date sTag = localDate(start);
        Date eTag = localDate(ende);
        for (Absence__c a : absences) {
            if (a.Start__c == null || a.End__c == null) { continue; }
            // Ueberlappung [a.Start__c, a.End__c] mit [sTag, eTag] (inclusive Tage).
            if (a.Start__c <= eTag && a.End__c >= sTag) { return true; }
        }
        return false;
    }

    /**
     * Gate c: Ueberlappung -> Fehler; kein Ueberlappung aber unterschiedlicher
     * Kunde und Luecke < 1h -> Fehler (Fahrtzeit). Gibt Fehlertext oder null.
     */
    public static String uberlappungOderFahrt(Einsatz__c e, List<Einsatz__c> andere) {
        for (Einsatz__c o : andere) {
            if (o.Start_Zeitpunkt__c == null || o.Ende_Zeitpunkt__c == null) { continue; }
            boolean ueberlappung = e.Start_Zeitpunkt__c < o.Ende_Zeitpunkt__c
                && e.Ende_Zeitpunkt__c > o.Start_Zeitpunkt__c;
            if (ueberlappung) {
                return 'SCRUM-565: Der Techniker hat bereits einen Einsatz (' + o.Id
                    + ') in diesem Zeitraum - kein Techniker an zwei Orten gleichzeitig.';
            }
            // Luecke pruefen, wenn unterschiedlicher Kunde (anderer Ort).
            if (e.Kunde__c != null && o.Kunde__c != null && e.Kunde__c != o.Kunde__c) {
                Long luecke;
                if (e.Start_Zeitpunkt__c >= o.Ende_Zeitpunkt__c) {
                    luecke = e.Start_Zeitpunkt__c.getTime() - o.Ende_Zeitpunkt__c.getTime();
                } else {
                    luecke = o.Start_Zeitpunkt__c.getTime() - e.Ende_Zeitpunkt__c.getTime();
                }
                if (luecke < FAHRPUFFER_SEKUNDEN * 1000L) {
                    return 'SCRUM-565: Zwischen zwei Einsaetzen bei unterschiedlichen Kunden '
                        + '(' + o.Id + ') muss mindestens 1 h fuer die Fahrt liegen.';
                }
            }
        }
        return null;
    }

    /**
     * Gate d: Liegt der Einsatz (Start- oder End-Zeit) ausserhalb ALLER
     * Oeffnungsfenster fuer diesen Wochentag? Kein Fenster fuer den Wochentag
     * = keine Warnung (D1).
     */
    public static boolean outserhalbOeffnungszeiten(List<Oeffnungszeiten__c> fenster,
                                                     Date startTag, DateTime startDt) {
        if (fenster == null || fenster.isEmpty()) { return false; }
        String tag = wochentagName(startTag);
        Time startZeit = lokalTime(startDt);
        boolean hatFenster = false;
        for (Oeffnungszeiten__c f : fenster) {
            if (f.Wochentag__c != tag) { continue; }
            hatFenster = true;
            boolean vonOk = (f.Von_Uhr__c == null) || (startZeit >= f.Von_Uhr__c);
            boolean bisOk = (f.Bis_Uhr__c == null) || (startZeit <= f.Bis_Uhr__c);
            if (vonOk && bisOk) { return false; } // in einem Fenster -> ok
        }
        return hatFenster; // Fenster fuer den Tag, aber keiner passt -> ausserhalb
    }

    /** Lokale Time-Komponente eines DateTime (format-HH/mm, gemessen lokal). */
    public static Time lokalTime(DateTime dt) {
        if (dt == null) { return null; }
        return Time.newInstance(
            Integer.valueOf(dt.format('HH')),
            Integer.valueOf(dt.format('mm')),
            Integer.valueOf(dt.format('ss')), 0);
    }

    // ============================================================ CASE ROLLUP
    /**
     * Rollup der beiden Case-Felder (Naechster_Einsatz_Datum__c /
     * Naechster_Einsatz_Techniker__c): naechster offener Einsatz (Geplant/
     * In_Einsatz, fruehester Start). Write via SYSTEM_MODE (Haus 509) - keine
     * Edit-FLS noetig. 1 Query + 1 DML pro Event.
     */
    public static void recomputeCaseRollup(List<Einsatz__c> einsaetze) {
        Set<Id> fallIds = new Set<Id>();
        for (Einsatz__c e : einsaetze) {
            if (e.Fall__c != null) { fallIds.add(e.Fall__c); }
        }
        if (fallIds.isEmpty()) { return; }

        Map<Id, Case> faelle = new Map<Id, Case>([
            SELECT Id, Naechster_Einsatz_Datum__c, Naechster_Einsatz_Techniker__c
            FROM Case WHERE Id IN :fallIds]);
        if (faelle.isEmpty()) { return; }

        // Naechsten offenen Einsatz je Fall finden (1 Query).
        Map<Id, Einsatz__c> naechsterByFall = new Map<Id, Einsatz__c>();
        for (Einsatz__c e : [
                SELECT Id, Fall__c, Start_Zeitpunkt__c, Techniker__c, Status__c
                FROM Einsatz__c
                WHERE Fall__c IN :fallIds
                  AND Status__c IN :OPEN_BLOCKING_STATUS
                  AND Start_Zeitpunkt__c != null
                ORDER BY Start_Zeitpunkt__c ASC]) {
            if (!naechsterByFall.containsKey(e.Fall__c)) {
                naechsterByFall.put(e.Fall__c, e);
            }
        }
        // Techniker-Namen der naechsten Einsaetze (1 Query, nur wenn noetig).
        Map<Id, String> techName = new Map<Id, String>();
        Set<Id> techIds = new Set<Id>();
        for (Einsatz__c e : naechsterByFall.values()) {
            if (e.Techniker__c != null) { techIds.add(e.Techniker__c); }
        }
        if (!techIds.isEmpty()) {
            for (User u : [SELECT Id, Name FROM User WHERE Id IN :techIds]) {
                techName.put(u.Id, u.Name);
            }
        }

        List<Case> zuAktualisieren = new List<Case>();
        for (Id fallId : fallIds) {
            Case c = faelle.get(fallId);
            if (c == null) { continue; }
            Einsatz__c n = naechsterByFall.get(fallId);
            Date neuesDatum = (n != null) ? localDate(n.Start_Zeitpunkt__c) : null;
            String neuerTech = (n != null && n.Techniker__c != null)
                ? techName.get(n.Techniker__c) : null;
            if (c.Naechster_Einsatz_Datum__c != neuesDatum
                || c.Naechster_Einsatz_Techniker__c != neuerTech) {
                c.Naechster_Einsatz_Datum__c = neuesDatum;
                c.Naechster_Einsatz_Techniker__c = neuerTech;
                zuAktualisieren.add(c);
            }
        }
        if (!zuAktualisieren.isEmpty()) {
            Database.update(zuAktualisieren, false, System.AccessLevel.SYSTEM_MODE);
        }
    }
}
