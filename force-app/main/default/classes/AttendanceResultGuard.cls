/**
 * [SCRUM-578] Guards fuer Course_Attendance__c (Haus-577/576-Muster):
 * (a) Erfassung/Aenderung von Attended/Result vor Close nur durch die
 *     zugewiesene Trainer-Person (Course_Date__r.Trainer__c) oder die
 *     resolvierte Programm-Owner-Person (Program_Owner__c ?? Course.OwnerId);
 * (b) nach Close (Results_Closed__c = true, Stand beim Speichern): nur
 *     Owner-Person UND Pflicht-Grund (Correction_Reason__c), Korrekturen
 *     stempelt der Guard systemseitig (Corrected_By/At);
 * (c) Loeschversuche -> addError (Korrektur ist der zugelassene Weg);
 * (d) Recorded_By/At und Is_Migrated__c system-verwaltet.
 * Insert stempelt Recorded_By/At. systemWrite laesst System-Pfade durch
 * (582-Import, Grant-Kontext).
 *
 * @author developer-agent
 * @date 2026-12-31
 */
public with sharing class AttendanceResultGuard {

    /** System-Schreibpfad-Flag (577-Muster): Import/Service umgehen die
     *  Personen-Gates; User-Pfade laufen durch. */
    @TestVisible public static Boolean systemWrite = false;

    public static void enforceNoDelete(List<Course_Attendance__c> oldList) {
        if (systemWrite) {
            return;
        }
        for (Course_Attendance__c a : oldList) {
            a.addError('SCRUM-578: course attendance records cannot be '
                + 'deleted - correct them instead (closed dates: programme '
                + 'owner with reason).');
        }
    }

    public static void enforceGuards(List<Course_Attendance__c> newList,
                                     Map<Id, Course_Attendance__c> oldMap) {
        if (systemWrite) {
            // System-Pfad: Stempel trotzdem setzen (Insert), Gates aus.
            stampRecords(newList, oldMap);
            return;
        }
        // Kandidaten: Insert (Stempel + Gate) oder Update mit
        // relevanter Feldaeenderung.
        List<Course_Attendance__c> toCheck = new List<Course_Attendance__c>();
        Set<Id> checkIds = new Set<Id>();
        for (Course_Attendance__c a : newList) {
            Course_Attendance__c old = a.Id == null ? null : oldMap.get(a.Id);
            if (old == null) {
                toCheck.add(a);
                continue;
            }
            Boolean relevant = old.Attended__c != a.Attended__c
                || old.Result__c != a.Result__c
                || old.Contact__c != a.Contact__c
                || old.Correction_Reason__c != a.Correction_Reason__c
                || old.Recorded_By__c != a.Recorded_By__c
                || old.Recorded_At__c != a.Recorded_At__c
                || old.Is_Migrated__c != a.Is_Migrated__c
                || old.Corrected_By__c != a.Corrected_By__c
                || old.Corrected_At__c != a.Corrected_At__c;
            if (relevant) {
                toCheck.add(a);
                checkIds.add(a.Id);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }
        // (d) System-verwaltete Felder: User-Aenderung abgelehnt.
        for (Course_Attendance__c a : newList) {
            Course_Attendance__c old = a.Id == null ? null : oldMap.get(a.Id);
            if (old == null) {
                continue;
            }
            if (old.Recorded_By__c != a.Recorded_By__c
                    || old.Recorded_At__c != a.Recorded_At__c
                    || old.Is_Migrated__c != a.Is_Migrated__c
                    || old.Corrected_By__c != a.Corrected_By__c
                    || old.Corrected_At__c != a.Corrected_At__c) {
                a.addError('SCRUM-578: Recorded/Corrected stamps and '
                    + 'Is_Migrated__c are system-managed and cannot be '
                    + 'changed.');
            }
        }
        // Termin-Kontext: EINE Query fuer alle beteiligten Termene.
        // MESSUNG (Testlauf 3): BEFORE-INSERT-Trigger-Zeilen tragen
        // Course_Date__r = null (Relationship wird vor dem Insert nicht
        // nachgeladen) - die Person-Gates liefen therefore ins Leere.
        // Deshalb kommt der Termin-Kontext frisch aus der DB.
        Set<Id> dateIds = new Set<Id>();
        for (Course_Attendance__c a : newList) {
            if (a.Course_Date__c != null) {
                dateIds.add(a.Course_Date__c);
            }
        }
        Map<Id, Course_Date__c> dateCtx = new Map<Id, Course_Date__c>();
        if (!dateIds.isEmpty()) {
            for (Course_Date__c cd : [
                    SELECT Id, Trainer__c, Results_Closed__c, Course__c,
                           Course__r.Program_Owner__c, Course__r.OwnerId
                    FROM Course_Date__c
                    WHERE Id IN :dateIds
                    WITH SYSTEM_MODE]) {
                dateCtx.put(cd.Id, cd);
            }
        }
        for (Course_Attendance__c a : toCheck) {
            Course_Attendance__c old = a.Id == null ? null : oldMap.get(a.Id);
            Course_Date__c cd = dateCtx.get(a.Course_Date__c);
            if (cd == null) {
                continue;
            }
            Id trainerId = cd.Trainer__c;
            Id resolvedOwner = cd.Course__r != null
                ? (cd.Course__r.Program_Owner__c != null
                    ? cd.Course__r.Program_Owner__c
                    : cd.Course__r.OwnerId)
                : null;
            Id userId = UserInfo.getUserId();
            Boolean isTrainer = trainerId != null && trainerId == userId;
            Boolean isOwner = resolvedOwner != null && resolvedOwner == userId;
            // Close-Status am SPEICHERN: DB-Stand des Termins zum
            // Trigger-Zeitpunkt (bei Insert der einzige verlaessliche).
            Boolean closedAtSave = cd.Results_Closed__c;
            if (old == null) {
                // (d) beim Insert: Is_Migrated ist system-verwaltet (582-
                // Import laeuft ueber systemWrite/API, nicht ueber User-DML).
                if (a.Is_Migrated__c) {
                    a.addError('SCRUM-578: Is_Migrated__c is system-managed '
                        + 'and cannot be set by users.');
                    continue;
                }
                // 575-PII-Gate: Contact__c ist required=false in Metadaten
                // (fieldPermissions-Deploy verweigert required-Felder),
                // die Existenzpflicht traegt dieser Null-Guard als sauberer
                // Apex-Fehler statt eines Plattform-Fehlers.
                if (a.Contact__c == null) {
                    a.addError('SCRUM-578: attendance requires a contact '
                        + '(PII gate - participant identity is mandatory).');
                    continue;
                }
                // Insert: vor Close Trainer oder Owner; nach Close Owner.
                if (closedAtSave && !isOwner) {
                    a.addError('SCRUM-578: the date is closed - only the '
                        + 'programme owner may record on a closed date.');
                } else if (!closedAtSave && !isTrainer && !isOwner) {
                    a.addError('SCRUM-578: only the assigned trainer or the '
                        + 'programme owner may record attendance.');
                }
            } else {
                Boolean resultTouched = old.Attended__c != a.Attended__c
                    || old.Result__c != a.Result__c
                    || old.Correction_Reason__c != a.Correction_Reason__c;
                if (closedAtSave) {
                    // (b) nach Close: nur Owner, Pflicht-Grund.
                    if (!isOwner) {
                        a.addError('SCRUM-578: the date is closed - only the '
                            + 'programme owner may correct results.');
                    } else if (resultTouched
                            && (a.Correction_Reason__c == null
                                || a.Correction_Reason__c.trim().length() == 0)) {
                        a.addError('SCRUM-578: a correction reason is '
                            + 'required for corrections after close.');
                    }
                } else if (resultTouched && !isTrainer && !isOwner) {
                    // (a) vor Close: Trainer oder Owner.
                    a.addError('SCRUM-578: only the assigned trainer or the '
                        + 'programme owner may record or change results.');
                }
            }
        }
        stampRecords(newList, oldMap);
    }

    /** Insert: Recorded_By/At setzen. Korrektur nach Close: Corrected-
     *  Stempel setzen (User-Kontext - die PS gibt Edit-FLS auf den
     *  Stempelfeldern frei, Haus-576-Muster fuer System-Stempel). */
    private static void stampRecords(List<Course_Attendance__c> newList,
                                     Map<Id, Course_Attendance__c> oldMap) {
        // Korrektur-Stempel nur bei geschlossenen Terminen: DB-Stand
        // (EINE Termin-Query fuer alle Update-Kandidaten).
        Set<Id> updDateIds = new Set<Id>();
        for (Course_Attendance__c a : newList) {
            Course_Attendance__c old = a.Id == null ? null : oldMap.get(a.Id);
            if (old != null && a.Course_Date__c != null) {
                updDateIds.add(a.Course_Date__c);
            }
        }
        Map<Id, Course_Date__c> closedDates = new Map<Id, Course_Date__c>();
        if (!updDateIds.isEmpty()) {
            for (Course_Date__c cd : [
                    SELECT Id, Results_Closed__c FROM Course_Date__c
                    WHERE Id IN :updDateIds AND Results_Closed__c = true
                    WITH SYSTEM_MODE]) {
                closedDates.put(cd.Id, cd);
            }
        }
        for (Course_Attendance__c a : newList) {
            Course_Attendance__c old = a.Id == null ? null : oldMap.get(a.Id);
            if (old == null) {
                if (a.Recorded_By__c == null) {
                    a.Recorded_By__c = UserInfo.getUserId();
                }
                if (a.Recorded_At__c == null) {
                    a.Recorded_At__c = Datetime.now();
                }
            } else {
                Boolean resultTouched = old.Attended__c != a.Attended__c
                    || old.Result__c != a.Result__c
                    || old.Correction_Reason__c != a.Correction_Reason__c;
                if (closedDates.containsKey(a.Course_Date__c) && resultTouched) {
                    a.Corrected_By__c = UserInfo.getUserId();
                    a.Corrected_At__c = Datetime.now();
                }
            }
        }
    }
}
