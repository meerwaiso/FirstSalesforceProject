/**
 * [SCRUM-578] System-Pfad: Ein Bestand (Result Passed + Attended) verleiht
 * die Qualifikation fuer JEWEILS eine Course_Device_Model__c-Zeile des
 * Kurses + Share auf den aktuellen Kontoeigentuermer (507-Manual-Share-
 * Form, Private OWD). Idempotenz ueber (Attendance__c, Device_Model__c)-
 * Anker: existiert fuer ein Paar schon eine Zeile, wird nicht doppelt
 * erzeugt. Nachbuchung = neuer Attendance-Record -> neue Zeile, die alte
 * bleibt unangetastet (AC3). Is_Migrated__c = true -> KEIN Grant (582-
 * Naht). Insert laeuft in SYSTEM_MODE (die Trainer-PS hat keine
 * Qualifikations-Rechte - eng halten nach Design).
 * Governor: pro Lauf konstant viele SOQLs, ein DML-Schritt fuer
 * Qualifikationen, einer fuer Shares - keine SOQL in Schleifen.
 *
 * @author developer-agent
 * @date 2026-12-31
 */
public with sharing class QualificationGrantService {

    public static void grantForAttendances(List<Course_Attendance__c> rows) {
        if (rows == null || rows.isEmpty()) {
            return;
        }
        // Nur qualifizierte Zeilen: Passed + attended + nicht migriert.
        List<Course_Attendance__c> qualifying = new List<Course_Attendance__c>();
        Set<Id> dateIds = new Set<Id>();
        for (Course_Attendance__c a : rows) {
            if (a.Result__c == 'Passed' && a.Attended__c && !a.Is_Migrated__c) {
                qualifying.add(a);
                dateIds.add(a.Course_Date__c);
            }
        }
        if (qualifying.isEmpty()) {
            return;
        }
        // EINE Query: Termin -> Kurs.
        Map<Id, Id> courseByDate = new Map<Id, Id>();
        for (Course_Date__c cd : [
                SELECT Id, Course__c FROM Course_Date__c
                WHERE Id IN :dateIds WITH SYSTEM_MODE]) {
            courseByDate.put(cd.Id, cd.Course__c);
        }
        Set<Id> courseIds = new Set<Id>(courseByDate.values());
        // EINE Query: Geraetemodelle aller Kurse im Scope.
        Map<Id, List<Id>> devicesByCourse = new Map<Id, List<Id>>();
        for (Course_Device_Model__c m : [
                SELECT Course__c, Product__c FROM Course_Device_Model__c
                WHERE Course__c IN :courseIds WITH SYSTEM_MODE]) {
            if (m.Product__c == null) {
                continue;
            }
            if (!devicesByCourse.containsKey(m.Course__c)) {
                devicesByCourse.put(m.Course__c, new List<Id>());
            }
            devicesByCourse.get(m.Course__c).add(m.Product__c);
        }
        // EINE Query: Gueltigkeits-Konfiguration der Kurse.
        Map<Id, Course__c> courseById = new Map<Id, Course__c>();
        for (Course__c k : [
                SELECT Id, Qualification_Valid_Months__c,
                       Qualification_Never_Expires__c
                FROM Course__c WHERE Id IN :courseIds WITH SYSTEM_MODE]) {
            courseById.put(k.Id, k);
        }
        // EINE Query: Konten der Teilnehmer (Employer-Rollup + Share-Ziel).
        Set<Id> contactIds = new Set<Id>();
        for (Course_Attendance__c a : qualifying) {
            if (a.Contact__c != null) {
                contactIds.add(a.Contact__c);
            }
        }
        Map<Id, Id> accountByContact = new Map<Id, Id>();
        if (!contactIds.isEmpty()) {
            for (Contact c : [
                    SELECT Id, AccountId FROM Contact
                    WHERE Id IN :contactIds WITH SYSTEM_MODE]) {
                if (c.AccountId != null) {
                    accountByContact.put(c.Id, c.AccountId);
                }
            }
        }
        // Idempotenz: existierende (Attendance, Device)-Paare (EINE Query).
        Set<String> existingPairs = new Set<String>();
        for (Qualification__c q : [
                SELECT Attendance__c, Device_Model__c FROM Qualification__c
                WHERE Attendance__c IN :qualifying WITH SYSTEM_MODE]) {
            existingPairs.add(q.Attendance__c + '_' + q.Device_Model__c);
        }
        List<Qualification__c> newQuals = new List<Qualification__c>();
        Date today = Date.today();
        for (Course_Attendance__c a : qualifying) {
            // 575-PII-Gate: ohne Person keine Qualifikation (der
            // Null-Guard des Guards faengt den User-Pfad; hier defensiv).
            if (a.Contact__c == null) {
                continue;
            }
            Id courseId = courseByDate.get(a.Course_Date__c);
            if (courseId == null) {
                continue;
            }
            List<Id> devices = devicesByCourse.containsKey(courseId)
                ? devicesByCourse.get(courseId) : new List<Id>();
            Course__c kurs = courseById.get(courseId);
            Date validFrom = today;
            Date validUntil = null;
            if (kurs != null && !kurs.Qualification_Never_Expires__c
                    && kurs.Qualification_Valid_Months__c != null) {
                validUntil = validFrom.addMonths(
                    Integer.valueOf(kurs.Qualification_Valid_Months__c));
            }
            Id employer = accountByContact.get(a.Contact__c);
            for (Id deviceId : devices) {
                String pairKey = a.Id + '_' + deviceId;
                if (existingPairs.contains(pairKey)) {
                    continue;
                }
                newQuals.add(new Qualification__c(
                    Contact__c = a.Contact__c,
                    Device_Model__c = deviceId,
                    Course__c = courseId,
                    Attendance__c = a.Id,
                    Valid_From__c = validFrom,
                    Valid_Until__c = validUntil,
                    Employer_Account__c = employer));
                existingPairs.add(pairKey);
            }
        }
        if (newQuals.isEmpty()) {
            return;
        }
        Database.insert(newQuals, false, AccessLevel.SYSTEM_MODE);
        // Share auf den aktuellen Kontoeigentuermer (507-Manual-Form).
        Set<Id> accountIds = new Set<Id>();
        for (Qualification__c q : newQuals) {
            if (q.Employer_Account__c != null) {
                accountIds.add(q.Employer_Account__c);
            }
        }
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        if (!accountIds.isEmpty()) {
            for (Account a : [
                    SELECT Id, OwnerId FROM Account
                    WHERE Id IN :accountIds WITH SYSTEM_MODE]) {
                ownerByAccount.put(a.Id, a.OwnerId);
            }
        }
        List<Qualification__Share> shares = new List<Qualification__Share>();
        for (Qualification__c q : newQuals) {
            Id ownerId = ownerByAccount.get(q.Employer_Account__c);
            if (ownerId == null) {
                continue;
            }
            Qualification__Share s = new Qualification__Share();
            s.ParentId = q.Id;
            s.UserOrGroupId = ownerId;
            s.AccessLevel = 'Read';
            s.RowCause = Schema.Qualification__Share.RowCause.Manual;
            shares.add(s);
        }
        if (!shares.isEmpty()) {
            try {
                Database.insert(shares, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-578 QualificationGrantService: share '
                    + 'insert failed: ' + e.getMessage());
            }
        }
    }
}
