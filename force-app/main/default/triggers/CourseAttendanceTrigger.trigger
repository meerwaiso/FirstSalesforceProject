/**
 * [SCRUM-578] Duenner Trigger (Hausregel: Logik im Handler/Service, ein
 * Trigger pro Objekt). Before traegt den Erfassungs-Guard
 * (AttendanceResultGuard: Personen-Gate, Close-Terminal, Korrektur-
 * Grund-Pflicht, System-Stempel, rejectDelete). After startet den
 * Qualifikations-Grant (QualificationGrantService: Passed+Attended ->
 * eine Qualifikation je Geraetemodell + Share auf den Kontoeigentuermer;
 * Idempotenz ueber den Attendance-Anker).
 */
trigger CourseAttendanceTrigger on Course_Attendance__c (before insert, before update, before delete, after insert, after update) {
    if (Trigger.isBefore) {
        if (Trigger.isDelete) {
            AttendanceResultGuard.enforceNoDelete(Trigger.old);
        } else {
            AttendanceResultGuard.enforceGuards(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter) {
        QualificationGrantService.grantForAttendances(Trigger.new);
    }
}
