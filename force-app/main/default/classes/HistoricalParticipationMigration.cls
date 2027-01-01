/**
 * [SCRUM-582] HistoricalParticipationMigration - Apex-Batch, der
 * historische Kursteilnahmen (~6000) aus einer CSV in einem
 * StaticResource in die 578-Objekte importiert (Course_Attendance__c
 * plus Qualification__c) plus Kurs-/Termin-Historienzeilen wo noetig.
 *
 * Warum Apex-Batch und nicht Data Loader / sf data bulk (ADR im
 * Design-Doc): Is_Migrated__c ist system-verwaltet ueber die Guards -
 * AttendanceResultGuard und DateCloseGuard tragen ein
 * @TestVisible systemWrite-Escape (578-Kommentare nennen den
 * 582-Import woertlich). Ein API-Pfad kann den Flag nicht setzen.
 *
 * CSV-Spalten (Default, PO-Flag): person_email, course_title,
 * course_date (JJJJ-MM-TT), attended (ja/nein), result
 * (Passed/Failed), valid_from, valid_until, device_model
 * (optional). Kopfzeile Pflicht.
 *
 * Seams (alle gemessen, Design-Doc):
 * - 580-Expiration filtert Is_Migrated__c=false (Batch Zeile 60).
 * - QualificationGrantService ueberspringt migrierte Zeilen
 *   (Bedingung !a.Is_Migrated__c) - der Batch grantet selbst in
 *   exakt der 578er-Form (Manual-Share auf den Account-Owner).
 * - 581-Controller schliesst migrierte Zeilen in Aggregationen ein.
 * - 580-Overview zaehlt gueltige migrierte Qualifikationen.
 *
 * PII (25215): Contact__c je Zeile verpflichtend - nicht
 * aufloesbare Personen werden uebersprungen (Zeilennummer im
 * Report). StaticResource-Loeschung nach Erfolgs-Lauf ist ein
 * Release-Org-Step.
 *
 * Lauf-Report (System.debug, Admin-Kontext): Zaehler plus
 * Grundzeilen. Keine PII jenseits von Zeilennummern.
 */
global class HistoricalParticipationMigration
        implements Database.Batchable<sObject>, Database.Stateful {

    private static final String DEFAULT_RESOURCE
        = 'SCRUM582_HistoricalParticipations';

    private final String resourceName;

    @TestVisible private Integer capPerRun = 10000;

    // Geparste CSV-Zeilen (start, einmal; Stateful traegt sie durch).
    private List<CsvRow> rows;

    // Lauf-Zaehler (Stateful -> finish-Report).
    @TestVisible private Integer cntCourses = 0;
    @TestVisible private Integer cntDates = 0;
    @TestVisible private Integer cntAttendance = 0;
    @TestVisible private Integer cntQuals = 0;
    @TestVisible private Integer cntShares = 0;
    @TestVisible private Integer skipDuplicate = 0;
    @TestVisible private Integer skipUnresolved = 0;
    @TestVisible private Integer skipMapping = 0;
    @TestVisible private Integer failRows = 0;
    @TestVisible private List<String> failDetails =
        new List<String>();
    @TestVisible private Integer processed = 0;
    @TestVisible private Integer importableCount = 0;
    @TestVisible private Integer attsBuilt = 0;

    private class CsvRow {
        Integer lineNo;
        String email;
        String courseTitle;
        Date courseDate;
        Boolean attended;
        String result;
        Date validFrom;
        Date validUntil;
        String deviceModel;
    }

    public HistoricalParticipationMigration() {
        this(DEFAULT_RESOURCE);
    }

    public HistoricalParticipationMigration(String resourceName) {
        this.resourceName = resourceName;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        rows = parseCsv();
        // Scope-Trigger: der Batch arbeitet an den geparsten Zeilen,
        // nicht am Scope. LIMIT 0 wuerde nie einen Chunk triggern
        // (gemischter Compile-/Laufzeit-Befund) - User LIMIT 1 ist
        // in jeder Org non-empty und lost genau EINEN execute-Call
        // aus; das interne Chunking (200) uebernimmt die Haus-Grosse.
        return Database.getQueryLocator(
            [SELECT Id FROM User LIMIT 1]);
    }

    public void execute(Database.BatchableContext bc,
                        List<sObject> scope) {
        if (rows == null) {
            rows = parseCsv();
        }
        // Internes Chunking: DML bei 200 (Haus-Groesse), Deckel
        // capPerRun. (sublist existiert in Apex nicht.)
        final Integer DML_CHUNK = 200;
        Integer remaining = Math.min(rows.size(), capPerRun);
        Integer offset = 0;
        while (offset < remaining) {
            Integer endIdx = Math.min(offset + DML_CHUNK, remaining);
            List<CsvRow> chunk = new List<CsvRow>();
            for (Integer i = offset; i < endIdx; i++) {
                chunk.add(rows.get(i));
            }
            offset = endIdx;
            processChunk(chunk);
        }
        List<CsvRow> rest = new List<CsvRow>();
        for (Integer i = remaining; i < rows.size(); i++) {
            rest.add(rows.get(i));
        }
        rows = rest;
    }

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM582-Migration-Report: processed=' + processed
            + ' courses=' + cntCourses
            + ' dates=' + cntDates
            + ' attendance=' + cntAttendance
            + ' quals=' + cntQuals
            + ' shares=' + cntShares
            + ' skipDup=' + skipDuplicate
            + ' skipUnresolved=' + skipUnresolved
            + ' skipMapping=' + skipMapping
            + ' failed=' + failRows);
        for (String d : failDetails) {
            System.debug(LoggingLevel.WARN,
                'SCRUM582-Migration-Fail: ' + d);
        }
    }

    // ---- Kernlogik je Chunk (konstante Queries, keine SOQL in
    // ---- Schleifen; SYSTEM_MODE fuer die Aufloesung).

    private void processChunk(List<CsvRow> chunk) {
        processed += chunk.size();
        // 1) Kontakte per E-Mail (case-insensitive).
        Set<String> emails = new Set<String>();
        for (CsvRow r : chunk) {
            if (String.isNotBlank(r.email)) {
                emails.add(r.email.toLowerCase());
            }
        }
        Map<String, Contact> contactByEmail =
            new Map<String, Contact>();
        if (!emails.isEmpty()) {
            for (Contact c : [
                    SELECT Id, Email, AccountId, Account.OwnerId
                    FROM Contact
                    WHERE Email IN :emails
                    WITH SYSTEM_MODE]) {
                if (String.isNotBlank(c.Email)) {
                    contactByEmail.put(
                        c.Email.toLowerCase(), c);
                }
            }
        }
        // 1b) Klassifizierung FRUEH: nur importierbare Zeilen
        // (Kontakt Aufloesbar + Mapping konsistent) bringen Kurs/
        // Termin-Anlage hervor - sonst erzeugt eine uebersprungene
        // Zeile-wir-kreiert-Termine (gemessener AC1-Befund: 5
        // Termine statt 4).
        Set<Integer> importable = new Set<Integer>();
        for (Integer ci = 0; ci < chunk.size(); ci++) {
            CsvRow rr = chunk.get(ci);
            if (resolveContact(rr, contactByEmail) == null) {
                continue;
            }
            if ('Passed' == rr.result && !rr.attended) {
                continue;
            }
            importable.add(ci);
            importableCount++;
        }

        // 2) Kurse per Title__c.
        Set<String> titles = new Set<String>();
        for (CsvRow r : chunk) {
            if (String.isNotBlank(r.courseTitle)) {
                titles.add(r.courseTitle);
            }
        }
        Map<String, Course__c> courseByTitle =
            new Map<String, Course__c>();
        if (!titles.isEmpty()) {
            for (Course__c k : [
                    SELECT Id, Title__c FROM Course__c
                    WHERE Title__c IN :titles
                    WITH SYSTEM_MODE]) {
                courseByTitle.put(k.Title__c, k);
            }
        }
        // Fehlende Kurse anlegen (PO-Flag: Katalog-Immission).
        List<Course__c> newCourses = new List<Course__c>();
        Map<String, Course__c> newCourseByTitle =
            new Map<String, Course__c>();
        for (Integer ci = 0; ci < chunk.size(); ci++) {
            if (!importable.contains(ci)) {
                continue;
            }
            CsvRow r = chunk.get(ci);
            if (String.isBlank(r.courseTitle)
                    || courseByTitle.containsKey(r.courseTitle)
                    || newCourseByTitle.containsKey(
                        r.courseTitle)) {
                continue;
            }
            // ABWEICHUNG vom Design (gemessen): Course__c hat kein
            // Description-Feld und das Standard-Name-Feld ist nicht
            // writeable (Autonummer) - ein Migrations-Marker ist ohne
            // neues Feld nicht setzbar (Design: keine neuen Felder).
            // Der Marker entfaellt; migrierte Kurse sind an
            // Results_Closed-Terminen plus Is_Migrated-Zeilen
            // identifizierbar.
            Course__c k = new Course__c(
                Title__c = r.courseTitle,
                Price__c = 0,
                Qualification_Never_Expires__c = true);
            newCourses.add(k);
            newCourseByTitle.put(r.courseTitle, k);
        }
        if (!newCourses.isEmpty()) {
            AttendanceResultGuard.systemWrite = true;
            DateCloseGuard.systemWrite = true;
            try {
                Database.insert(newCourses, false,
                    AccessLevel.SYSTEM_MODE);
                cntCourses += newCourses.size();
            } finally {
                AttendanceResultGuard.systemWrite = false;
                DateCloseGuard.systemWrite = false;
            }
            for (Course__c k : newCourses) {
                courseByTitle.put(k.Title__c, k);
            }
        }
        // 3) Termine per (Course__c, Date__c).
        Set<Id> courseIds = new Set<Id>();
        for (Integer ci = 0; ci < chunk.size(); ci++) {
            if (!importable.contains(ci)) {
                continue;
            }
            Course__c k = resolveCourse(chunk.get(ci), courseByTitle,
                newCourseByTitle);
            if (k != null) {
                courseIds.add(k.Id);
            }
        }
        Map<String, Course_Date__c> dateByKey =
            new Map<String, Course_Date__c>();
        if (!courseIds.isEmpty()) {
            for (Course_Date__c t : [
                    SELECT Id, Course__c, Date__c
                    FROM Course_Date__c
                    WHERE Course__c IN :courseIds
                    WITH SYSTEM_MODE]) {
                dateByKey.put(t.Course__c + '|' + t.Date__c, t);
            }
        }
        // Fehlende Termine anlegen (terminal closed, Capacity 1).
        List<Course_Date__c> newDates = new List<Course_Date__c>();
        Map<String, Course_Date__c> newDateByKey =
            new Map<String, Course_Date__c>();
        for (Integer ci = 0; ci < chunk.size(); ci++) {
            if (!importable.contains(ci)) {
                continue;
            }
            CsvRow r = chunk.get(ci);
            Course__c k = resolveCourse(r, courseByTitle,
                newCourseByTitle);
            if (k == null || r.courseDate == null) {
                continue;
            }
            String key = k.Id + '|' + r.courseDate;
            if (dateByKey.containsKey(key)
                    || newDateByKey.containsKey(key)) {
                continue;
            }
            Course_Date__c t = new Course_Date__c(
                Course__c = k.Id,
                Date__c = r.courseDate,
                Location_Type__c = 'Own_Premises',
                Capacity__c = 1,
                Results_Closed__c = true);
            newDates.add(t);
            newDateByKey.put(key, t);
        }
        if (!newDates.isEmpty()) {
            AttendanceResultGuard.systemWrite = true;
            DateCloseGuard.systemWrite = true;
            try {
                Database.insert(newDates, false,
                    AccessLevel.SYSTEM_MODE);
                cntDates += newDates.size();
            } finally {
                AttendanceResultGuard.systemWrite = false;
                DateCloseGuard.systemWrite = false;
            }
            for (Course_Date__c t : newDates) {
                dateByKey.put(t.Course__c + '|' + t.Date__c, t);
            }
        }
        // 4) Dedup: existierende Teilnahmen je (Contact, Termin).
        Set<Id> contactIds = new Set<Id>();
        Set<Id> terminIds = new Set<Id>();
        for (CsvRow r : chunk) {
            Contact c = resolveContact(r, contactByEmail);
            if (c != null) {
                contactIds.add(c.Id);
            }
            Course_Date__c t = resolveDate(r, courseByTitle,
                newCourseByTitle, dateByKey, newDateByKey);
            if (t != null) {
                terminIds.add(t.Id);
            }
        }
        Set<String> existingPairs = new Set<String>();
        if (!contactIds.isEmpty() && !terminIds.isEmpty()) {
            for (Course_Attendance__c a : [
                    SELECT Contact__c, Course_Date__c
                    FROM Course_Attendance__c
                    WHERE Contact__c IN :contactIds
                    AND Course_Date__c IN :terminIds
                    WITH SYSTEM_MODE]) {
                existingPairs.add(a.Contact__c + '|'
                    + a.Course_Date__c);
            }
        }
        // 5) Teilnahme-Inserts bauen (Skip-Logik zuerst).
        List<Course_Attendance__c> atts =
            new List<Course_Attendance__c>();
        List<CsvRow> attRows = new List<CsvRow>();
        Map<Id, Id> qualByAtt = new Map<Id, Id>();
        for (CsvRow r : chunk) {
            Contact c = resolveContact(r, contactByEmail);
            if (c == null) {
                skipUnresolved++;
                failDetails.add('Zeile ' + r.lineNo
                    + ': Person nicht aufloesbar (' + r.email + ')');
                continue;
            }
            // Mapping-Konsistenz (578-VR SCRUM578_Result_Rule):
            // Passed erfordert Attended=true. VOR der Termin-
            // Aufloesung (eine widrige Zeile bringt keinen Termin-
            // Anlagewunsch hervor und soll auch nicht als
            // 'nicht aufloesbar' gelten).
            if ('Passed' == r.result && !r.attended) {
                skipMapping++;
                failDetails.add('Zeile ' + r.lineNo
                    + ': Mapping-Widrigkeit (Passed ohne Attendance)');
                continue;
            }
            Course_Date__c t = resolveDate(r, courseByTitle,
                newCourseByTitle, dateByKey, newDateByKey);
            if (t == null) {
                skipMapping++;
                failDetails.add('Zeile ' + r.lineNo
                    + ': Kurs/Termin nicht aufloesbar');
                continue;
            }
            String pairKey = c.Id + '|' + t.Id;
            if (existingPairs.contains(pairKey)) {
                skipDuplicate++;
                failDetails.add('Zeile ' + r.lineNo
                    + ': Duplikat (Kontakt+Termin vorhanden)');
                continue;
            }
            existingPairs.add(pairKey);
            Course_Attendance__c a = new Course_Attendance__c(
                Contact__c = c.Id,
                Course_Date__c = t.Id,
                Attended__c = r.attended,
                Result__c = r.result,
                Is_Migrated__c = true);
            atts.add(a);
            attRows.add(r);
            attsBuilt++;
        }
        if (atts.isEmpty()) {
            return;
        }
        // 6) Insert (systemWrite um die DML; Partial-Erfolg).
        AttendanceResultGuard.systemWrite = true;
        DateCloseGuard.systemWrite = true;
        try {
            Database.insert(atts, false, AccessLevel.SYSTEM_MODE);
        } finally {
            AttendanceResultGuard.systemWrite = false;
            DateCloseGuard.systemWrite = false;
        }
        Integer okCount = 0;
        for (Integer i = 0; i < atts.size(); i++) {
            if (atts[i].Id != null) {
                okCount++;
            } else {
                failRows++;
                failDetails.add('Zeile '
                    + attRows.get(i).lineNo + ': Insert fehlgeschlagen');
            }
        }
        cntAttendance += okCount;
        // 7) Qualifikationen fuer Passed+Attended-Zeilen.
        List<Qualification__c> quals = new List<Qualification__c>();
        // SCRUM-585: Quellzeilen-Index je Qual mitfuehren - 'quals'
        // ist eine GEFILTERTE Teilmenge von 'attRows' (nur
        // Passed+Attended), die Indizes laufen sonst auseinander,
        // sobald eine Nicht-Qual-Zeile davor steht.
        List<Integer> qualSrcIdx = new List<Integer>();
        for (Integer i = 0; i < attRows.size(); i++) {
            CsvRow r = attRows.get(i);
            Course_Attendance__c a = atts.get(i);
            if (a.Id == null || 'Passed' != r.result
                    || !r.attended) {
                continue;
            }
            Contact c = resolveContact(r, contactByEmail);
            Course__c k = resolveCourse(r, courseByTitle,
                newCourseByTitle);
            Qualification__c q = new Qualification__c(
                Contact__c = c.Id,
                Course__c = k != null ? k.Id : null,
                Device_Model__c = null,
                Employer_Account__c = c.AccountId,
                Attendance__c = a.Id,
                Valid_From__c = r.validFrom,
                Valid_Until__c = r.validUntil,
                Is_Migrated__c = true);
            quals.add(q);
            qualSrcIdx.add(i);
        }
        if (quals.isEmpty()) {
            return;
        }
        // device_model mappen (PO-Flag: falls Spalte vorhanden).
        // device_model -> Product2-Lookup (optional: wenn die
        // Spalte leer oder das Produkt nicht existiert, bleibt
        // Device_Model__c null - die Qualifikation wird trotzdem
        // importiert).
        Set<String> modelNames = new Set<String>();
        for (CsvRow r : attRows) {
            if (String.isNotBlank(r.deviceModel)) {
                modelNames.add(r.deviceModel);
            }
        }
        Map<String, Id> modelByName = new Map<String, Id>();
        if (!modelNames.isEmpty()) {
            try {
                for (Product2 p : [
                        SELECT Id, Name FROM Product2
                        WHERE Name IN :modelNames
                        WITH SYSTEM_MODE]) {
                    modelByName.put(p.Name, p.Id);
                }
            } catch (Exception e) {
                // Product2 existiert nicht in dieser Org - kein
                // Fehler, nur kein Mapping.
                modelByName = new Map<String, Id>();
            }
        }
        for (Integer i = 0; i < quals.size(); i++) {
            // SCRUM-585:QUELLZEILE ueber qualSrcIdx - nicht i.
            CsvRow r = attRows.get(qualSrcIdx.get(i));
            if (String.isNotBlank(r.deviceModel)
                    && modelByName.containsKey(r.deviceModel)) {
                quals.get(i).Device_Model__c
                    = modelByName.get(r.deviceModel);
            }
        }
        AttendanceResultGuard.systemWrite = true;
        try {
            Database.insert(quals, false, AccessLevel.SYSTEM_MODE);
        } finally {
            AttendanceResultGuard.systemWrite = false;
        }
        Integer qualOk = 0;
        for (Qualification__c q : quals) {
            if (q.Id != null) {
                qualOk++;
            }
        }
        cntQuals += qualOk;
        // 8) Shares in exakt der 578er-Form (QualificationGrantService).
        Set<Id> accountIds = new Set<Id>();
        for (Qualification__c q : quals) {
            if (q.Id != null && q.Employer_Account__c != null) {
                accountIds.add(q.Employer_Account__c);
            }
        }
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        if (!accountIds.isEmpty()) {
            for (Account a : [
                    SELECT Id, OwnerId FROM Account
                    WHERE Id IN :accountIds
                    WITH SYSTEM_MODE]) {
                ownerByAccount.put(a.Id, a.OwnerId);
            }
        }
        List<Qualification__Share> shares =
            new List<Qualification__Share>();
        for (Qualification__c q : quals) {
            if (q.Id == null) {
                continue;
            }
            Id ownerId = ownerByAccount.get(q.Employer_Account__c);
            if (ownerId == null) {
                continue;
            }
            Qualification__Share s = new Qualification__Share();
            s.ParentId = q.Id;
            s.UserOrGroupId = ownerId;
            s.AccessLevel = 'Read';
            s.RowCause
                = Schema.Qualification__Share.RowCause.Manual;
            shares.add(s);
        }
        if (!shares.isEmpty()) {
            try {
                Database.insert(shares, false,
                    AccessLevel.SYSTEM_MODE);
                cntShares += shares.size();
            } catch (Exception e) {
                failRows++;
                failDetails.add('Share-Insert fehlgeschlagen: '
                    + e.getMessage());
            }
        }
    }

    // ---- CSV-Parse (einmalig in start).

    private List<CsvRow> parseCsv() {
        List<CsvRow> out = new List<CsvRow>();
        // (Gemessen: StaticResource hat kein DeveloperName in SOQL
        // - das Feld heisst Name.)
        StaticResource sr = [
            SELECT Body FROM StaticResource
            WHERE Name = :resourceName LIMIT 1];
        String content = sr.Body.toString();
        List<String> lines = content.split('\n');
        // Kopfzeile ueberspringen (Gemessen: die StaticResource
        // Traegt eine Kopfzeile; Zusaetzlich wirft Apex String.split
        // nachführende LEERE Felder weg - Zeilen mit leeren
        // Spalten wurden sonst unten durchfallen).
        for (Integer i = 1; i < lines.size(); i++) {
            String line = lines[i].trim();
            if (String.isBlank(line)) {
                continue;
            }
            List<String> cols = splitCsvLine(line);
            // (Gemessen: Apex String.split verwirft nachführende
            // leere Felder - ZUERST auffuellen, DANN pruefen; sonst
            // fallen Zeilen mit leeren Endspalten durch den
            // Spalten-Check. Der Check selbst entfaellt: aufgefuellte
            // Zeilen haben immer 8 Spalten, fehlende Werte werden
            // stromab als null behandelt.)
            while (cols.size() < 8) {
                cols.add('');
            }
            CsvRow r = new CsvRow();
            r.lineNo = i + 1;
            r.email = cols.get(0).trim();
            r.courseTitle = cols.get(1).trim();
            r.courseDate = parseDate(cols.get(2).trim());
            r.attended = parseBool(cols.get(3).trim());
            r.result = cols.get(4).trim();
            r.validFrom = parseDate(cols.get(5).trim());
            r.validUntil = parseDate(cols.get(6).trim());
            r.deviceModel = cols.size() > 7
                ? cols.get(7).trim() : null;
            out.add(r);
        }
        return out;
    }

    /** Minimal-CSV-Split (keine verschachtelten Quotes im Scope). */
    private List<String> splitCsvLine(String line) {
        List<String> out = new List<String>();
        for (String part : line.split(',')) {
            out.add(part);
        }
        return out;
    }

    private Date parseDate(String s) {
        if (String.isBlank(s)) {
            return null;
        }
        try {
            return Date.valueOf(s);
        } catch (Exception e) {
            return null;
        }
    }

    private Boolean parseBool(String s) {
        if (String.isBlank(s)) {
            return false;
        }
        String v = s.toLowerCase();
        return v == 'ja' || v == 'true' || v == 'yes' || v == '1';
    }

    private Contact resolveContact(CsvRow r,
            Map<String, Contact> byEmail) {
        if (String.isBlank(r.email)) {
            return null;
        }
        return byEmail.containsKey(r.email.toLowerCase())
            ? byEmail.get(r.email.toLowerCase()) : null;
    }

    private Course__c resolveCourse(CsvRow r,
            Map<String, Course__c> existing,
            Map<String, Course__c> fresh) {
        if (String.isBlank(r.courseTitle)) {
            return null;
        }
        if (existing.containsKey(r.courseTitle)) {
            return existing.get(r.courseTitle);
        }
        return fresh.containsKey(r.courseTitle)
            ? fresh.get(r.courseTitle) : null;
    }

    private Course_Date__c resolveDate(CsvRow r,
            Map<String, Course__c> courseByTitle,
            Map<String, Course__c> newCourseByTitle,
            Map<String, Course_Date__c> existing,
            Map<String, Course_Date__c> fresh) {
        Course__c k = resolveCourse(r, courseByTitle,
            newCourseByTitle);
        if (k == null || r.courseDate == null) {
            return null;
        }
        String key = k.Id + '|' + r.courseDate;
        if (existing.containsKey(key)) {
            return existing.get(key);
        }
        return fresh.containsKey(key) ? fresh.get(key) : null;
    }
}