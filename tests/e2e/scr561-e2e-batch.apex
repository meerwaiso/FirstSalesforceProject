// SCRUM-561 AC7: Reminder-Batch manuell ausfuehren (simuliert den 05:00-Lauf
// desSchedulers Job 08eWU00000y46AsYAI). Laeuft NACH dem Seed, solange die
// ueberfaellige Delta-Geste existiert. Der Batch remindet JEDE ueberfaellige
// Geste in der Org (aktuell genau 1 Fixture).
Database.executeBatch(new GoodwillReminderBatch());
System.debug('SCR561-E2E-BATCH-STARTED');