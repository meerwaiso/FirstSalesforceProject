/**
 * SCRUM-542: Trigger für Task — dünner Dispatcher (Haus-Muster 413).
 * Ein Handler-Aufruf pro Durchlauf (bulk-sicher). Prädikate und Verhalten:
 * MissedCallStreakHandler (Subject='Call' + WhoId-003 + ActivityDate;
 * Status!='Completed' beim Insert = verpasst, 'Completed' = erreicht).
 */
trigger MissedCallStreakTrigger on Task (after insert, after update, after delete) {
    if (Trigger.isInsert) {
        MissedCallStreakHandler.handleTaskInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        MissedCallStreakHandler.handleTaskUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isDelete) {
        MissedCallStreakHandler.handleTaskDelete(Trigger.old);
    }
}