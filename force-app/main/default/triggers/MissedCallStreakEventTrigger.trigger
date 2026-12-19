/**
 * SCRUM-542: Trigger für Event — beendete Termine resetten den Streak
 * (End-Regel Haus 504). Dünner Dispatcher, ein Handler-Aufruf pro Durchlauf.
 * Kein Delete/Undo-Zweig: ein stattgefundenes Treffen bleibt stattgefundene
 * Realität — Reset ist monoton (Design ADR).
 */
trigger MissedCallStreakEventTrigger on Event (after insert, after update) {
    MissedCallStreakHandler.handleEventUpsert(Trigger.new);
}