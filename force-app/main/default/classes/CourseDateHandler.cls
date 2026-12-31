/**
 * [SCRUM-574] Trainer-Guards fuer Course_Date__c (Design docs/SCRUM-574-design.md).
 *
 * G1 Freigabe:   (Course, Trainer) muss in Course_Trainer__c existieren.
 * G2 Abwesenheit: kein Absence__c-Fenster darf Date__c abdecken
 *                (Start__c <= d AND (End__c == null OR End__c >= d));
 *                unbefristete Abwesenheit (End__c leer) BLOCKIERT bewusst
 *                (Design-Abweichung zu SCRUM-457, dort wird sie nur versteckt).
 * G3 Doppelbelegung: kein anderer Termin mit gleichem Trainer am selben Tag
 *                (Id != self); auch innerhalb eines Bulk-Runs (Trigger.new).
 * G4 Vergangenheits-Sperre (nur Update): Date__c < TODAY und
 *                Capacity__c/Min_Participants__c geaendert -> Fehler.
 *
 * Bulkification (Design): drei konstante SOQLs pro Trigger-Event
 * (Q-approvals, Q-absences, Q-dates), keine SOQL in Schleifen, kein
 * Per-Record-DML. Fehler via addError (gemessen: AuraHandledException
 * wirft LimitException ausserhalb VF/Aura - Haus-Regel 457 gilt nur
 * fuer Controller-Kontext, nicht fuer Trigger).
 *
 * Residual-Race (ehrliche Grenze): zwei wirklich simultane Saves mit
 * gleichem Trainer+Tag koennen beide an G3 vorbei - volle Serialisierung
 * ist das Ueberbuchungs-AC von SCRUM-575.
 *
 * FLS-Hinweis (gemessen SCRUM-459/505): Trigger-SOQL laeuft im FLS-Modus
 * des agierenden Users - daher Read-FLS auf Absence__c in
 * SCRUM574_Training_Management.
 */
public with sharing class CourseDateHandler {

    public static void enforceGuards(List<Course_Date__c> newList,
                                     Map<Id, Course_Date__c> oldMap,
                                     Boolean isUpdate) {
        // ---- G4: Vergangenheits-Sperre (nur Update, trainerunabhaengig) ----
        if (isUpdate) {
            Date heute = Date.today();
            for (Course_Date__c cd : newList) {
                Course_Date__c old = oldMap.get(cd.Id);
                if (old == null || cd.Date__c == null) {
                    continue;
                }
                Boolean capacityChanged = old.Capacity__c != cd.Capacity__c;
                Boolean minChanged = old.Min_Participants__c != cd.Min_Participants__c;
                if (cd.Date__c < heute && (capacityChanged || minChanged)) {
                    cd.addError(
                        'SCRUM-574 G4: Capacity/Minimum participants of a past date ('
                        + cd.Date__c + ') can no longer be changed.');
                }
            }
        }

        // ---- Sammel-Kandidaten fuer G1-G3 ----
        // Insert: Trainer gesetzt. Update: Trainer/Date/Course geaendert.
        List<Course_Date__c> toCheck = new List<Course_Date__c>();
        Set<Id> trainerIds = new Set<Id>();
        Set<Id> courseIds = new Set<Id>();
        Set<Date> dateSet = new Set<Date>();
        for (Course_Date__c cd : newList) {
            if (cd.Trainer__c == null || cd.Date__c == null) {
                continue;
            }
            Boolean relevant;
            if (!isUpdate) {
                relevant = true;
            } else {
                Course_Date__c old = oldMap.get(cd.Id);
                relevant = old != null
                    && (old.Trainer__c != cd.Trainer__c
                        || old.Date__c != cd.Date__c
                        || old.Course__c != cd.Course__c);
            }
            if (relevant) {
                toCheck.add(cd);
                trainerIds.add(cd.Trainer__c);
                courseIds.add(cd.Course__c);
                dateSet.add(cd.Date__c);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }

        // ---- Q1: Freigegebene Trainer-Paare ----
        Set<String> approvedPairs = new Set<String>();
        for (Course_Trainer__c ct : [
                SELECT Course__c, Trainer__c
                FROM Course_Trainer__c
                WHERE Course__c IN :courseIds AND Trainer__c IN :trainerIds]) {
            approvedPairs.add(ct.Course__c + '_' + ct.Trainer__c);
        }

        // ---- Q2: Abwesenheiten der Trainer (Fensterueberschneidung) ----
        Date minDate = null;
        Date maxDate = null;
        for (Date d : dateSet) {
            if (minDate == null || d < minDate) { minDate = d; }
            if (maxDate == null || d > maxDate) { maxDate = d; }
        }
        List<Absence__c> absences = [
                SELECT Absent_User__c, Start__c, End__c
                FROM Absence__c
                WHERE Absent_User__c IN :trainerIds
                  AND Start__c <= :maxDate
                  AND (End__c = null OR End__c >= :minDate)];
        // Index: Trainer -> Liste von (start, end)
        Map<Id, List<Absence__c>> absByTrainer = new Map<Id, List<Absence__c>>();
        for (Absence__c a : absences) {
            if (!absByTrainer.containsKey(a.Absent_User__c)) {
                absByTrainer.put(a.Absent_User__c, new List<Absence__c>());
            }
            absByTrainer.get(a.Absent_User__c).add(a);
        }

        // ---- Q3: Andere Termine gleicher Trainer (Fremddaten) ----
        Set<String> foreignPairs = new Set<String>();
        Set<Id> selfIds = new Set<Id>();
        for (Course_Date__c cd : toCheck) {
            selfIds.add(cd.Id);
        }
        for (Course_Date__c other : [
                SELECT Id, Trainer__c, Date__c
                FROM Course_Date__c
                WHERE Trainer__c IN :trainerIds AND Date__c IN :dateSet]) {
            if (!selfIds.contains(other.Id)) {
                foreignPairs.add(other.Trainer__c + '_' + other.Date__c);
            }
        }

        // ---- G1-G3 pro Datensatz; intra-Bulk-Dopplung via batchPairs ----
        Set<String> batchPairs = new Set<String>();
        for (Course_Date__c cd : toCheck) {
            String pairKey = cd.Course__c + '_' + cd.Trainer__c;
            if (!approvedPairs.contains(pairKey)) {
                cd.addError(
                    'SCRUM-574 G1: Trainer is not approved for this course.');
                continue;
            }
            String dayKey = cd.Trainer__c + '_' + cd.Date__c;
            if (foreignPairs.contains(dayKey) || !batchPairs.add(dayKey)) {
                cd.addError(
                    'SCRUM-574 G3: Trainer already holds another date on '
                    + cd.Date__c + '.');
                continue;
            }
            List<Absence__c> trainerAbsences = absByTrainer.get(cd.Trainer__c);
            if (trainerAbsences != null) {
                for (Absence__c a : trainerAbsences) {
                    Boolean covered = a.Start__c <= cd.Date__c
                        && (a.End__c == null || a.End__c >= cd.Date__c);
                    if (covered) {
                        cd.addError(
                            'SCRUM-574 G2: Trainer is absent on ' + cd.Date__c + '.');
                        break;
                    }
                }
            }
        }
    }
}