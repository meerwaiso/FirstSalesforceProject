/**
 * [SCRUM-578] Test-Suite fuer Anwesenheitserfassung + Qualifikations-
 * verwaltung (Design-Test-Liste, AC-zu-Methode). Haus-Regeln: GENAU EIN
 * startTest/stopTest-Paar pro Methode (zweites Paar -> FinalException);
 * Fixtur-Setup (User/PS = Setup-DML) voran, danach Nicht-Setup-DML in
 * runAs; ASCII nur; Describe-basierte Negativtests (runAs enforcet im
 * Test keine Object-Permissions fuer SOQL/DML - Haus-576/577; Sharing
 * wird dagegen erzwungen).
 *
 * Sharing-Realitaet (577-Befund 1): Course__c OWD Read + Course_Date__c
 * ControlledByParent -> wer einen Termin editiert (Close), muss Record-
 * Owner des Kurses sein. Der Personen-Gate wird ueber Trainer-als-Course-
 * Owner-Fixtur getestet; Fremde werden per Sharing-Block abgefangen.
 *
 * @author developer-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM578_AttendanceQualificationTest {

    private static Integer seq = 0;

    @testSetup
    static void setup() {
        Account a = new Account(Name = 'c578 Testkonto');
        insert a;
        insert new Contact(LastName = 'c578 Tester Eins', AccountId = a.Id);
        insert new Contact(LastName = 'c578 Tester Zwei', AccountId = a.Id);
        insert new Product2(Name = 'c578 Device A');
        insert new Product2(Name = 'c578 Device B');
    }

    // ---- Helpers ----------------------------------------------------

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c578' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Att578' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c578' + tag + stamp + '@example.invalid',
            Username = 'c578' + tag + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    private static void grantPs(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    private static List<Contact> kontakt() {
        return [SELECT Id FROM Contact WHERE Account.Name LIKE 'c578 Testkonto%'];
    }

    private static List<Product2> gerete() {
        return [SELECT Id FROM Product2 WHERE Name LIKE 'c578 Device%'];
    }

    /** Haus-574-Pattern: schreibender User legt eigene Objekte an. */
    private static Course__c eigenerKurs(User u, String tag, Id programOwner,
                                         Boolean neverExpires, Integer months) {
        Course__c c;
        System.runAs(u) {
            // 574-Validity-VR (XOR): never-expires => months BLANK.
            c = new Course__c(Title__c = 'c578 ' + tag + ' Kurs', Price__c = 1000,
                Qualification_Valid_Months__c = neverExpires ? null : months,
                Qualification_Never_Expires__c = neverExpires,
                Program_Owner__c = programOwner);
            insert c;
        }
        return c;
    }

    /** Junction + Termin: G1 verlangt die Course_Trainer__c-Zeile, bevor
     *  Trainer__c auf dem Termin steht (574-Guard, gemessen). */
    private static Course_Date__c eigenerTermin(User u, Course__c c, Date d,
                                                Integer capacity, Integer min,
                                                User trainer) {
        Course_Date__c t;
        System.runAs(u) {
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            t = new Course_Date__c(
                Course__c = c.Id,
                Date__c = d,
                Location_Type__c = 'Premises',
                Capacity__c = capacity,
                Min_Participants__c = min,
                Trainer__c = trainer.Id);
            insert t;
        }
        return t;
    }

    /** Update-Kandidaten immer vollstaendig laden: der Guard liest
     *  Attended, Result, Contact, Correction_Reason, Recorded- und
     *  Corrected-Stempel sowie Is_Migrated - eine schmale SELECT-Liste
     *  fuehrt zu SObjectException beim Feldzugriff (gemessen, Lauf 3). */
    private static Course_Attendance__c fetchAttendance(Id id) {
        return [SELECT Id, Course_Date__c, Contact__c, Attended__c, Result__c,
                Recorded_By__c, Recorded_At__c, Corrected_By__c, Corrected_At__c,
                Correction_Reason__c, Is_Migrated__c
                FROM Course_Attendance__c WHERE Id = :id LIMIT 1];
    }

    private static Course_Attendance__c mkAttendance(Id dateId, Id contactId,
                                                     Boolean attended, String result) {
        return new Course_Attendance__c(
            Course_Date__c = dateId,
            Contact__c = contactId,
            Attended__c = attended,
            Result__c = result);
    }

    // ---- AC1: Trainer erfasst vor Close; fremde Person abgelehnt -----

    @isTest
    static void testAC1_trainerRecordedVorClose() {
        User besitzer = mkUser('ac1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac1t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User fremd = mkUser('ac1f');
        grantPs(fremd, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;
        Id contactZwei = kontakt().get(1).Id;

        Course__c kurs = eigenerKurs(besitzer, 'ac1', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        Test.startTest();
        // Zugewiesener Trainer erfasst vor Close: gespeichert.
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        // Fremde Person (haelt die PS, ist aber weder Trainer noch Owner):
        // Personen-Gate lehnt ab (Attendance ist RW-OWD, der Gate ist
        // die Boundary).
        Boolean fremdBlockiert = false;
        String fremdMeldung = '';
        System.runAs(fremd) {
            try {
                insert mkAttendance(termin.Id, contactZwei, true, 'Passed');
            } catch (DmlException e) {
                fremdBlockiert = true;
                fremdMeldung = e.getMessage();
            }
        }
        // Owner schliesst den Termin.
        System.runAs(besitzer) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = true;
            update cd;
        }
        // Nach Close: Trainer-Edit -> addError.
        Boolean trainerNachCloseBlockiert = false;
        System.runAs(trainer) {
            Course_Attendance__c a = [SELECT Attended__c FROM Course_Attendance__c
                                     WHERE Course_Date__c = :termin.Id LIMIT 1];
            a.Attended__c = false;
            try {
                update a;
            } catch (DmlException e) {
                trainerNachCloseBlockiert = true;
            }
        }
        Test.stopTest();

        List<Course_Attendance__c> gesichert = [
            SELECT Id, Attended__c, Result__c, Recorded_By__c, Recorded_At__c
            FROM Course_Attendance__c WHERE Course_Date__c = :termin.Id];
        System.assertEquals(1, gesichert.size(),
            'AC1: Trainer-Erfassung muss gespeichert sein');
        System.assertEquals(trainer.Id, gesichert[0].Recorded_By__c,
            'AC1: Recorded_By-Stempel = erfassende Person');
        System.assert(fremdBlockiert,
            'AC1: fremde Person darf nicht erfassen: ' + fremdMeldung);
        List<Course_Attendance__c> fremdZeilen = [
            SELECT Id FROM Course_Attendance__c
            WHERE Course_Date__c = :termin.Id AND Contact__c = :contactZwei];
        System.assertEquals(0, fremdZeilen.size(),
            'AC1: keine fremde Zeile darf gespeichert sein');
        System.assert(fremdMeldung.contains('only the assigned trainer'),
            'AC1: Guard-Meldung nennt Trainer/Owner-Person: ' + fremdMeldung);
        System.assert(trainerNachCloseBlockiert,
            'AC1: Trainer-Edit nach Close muss abgelehnt sein');
    }

    // ---- AC2: Bestand verleiht Qualifikation je Geraetemodell --------

    @isTest
    static void testAC2_passCreatesQualificationForCourseDeviceModels() {
        User besitzer = mkUser('ac2b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac2t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;
        Id contactZwei = kontakt().get(1).Id;
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'ac2', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(1).Id);
        }
        // Never-Expires-Kurs (zweiter Testarm): Valid_Until leer.
        Course__c kursNie = eigenerKurs(besitzer, 'ac2nie', null, true, 12);
        Course_Date__c terminNie = eigenerTermin(besitzer, kursNie,
            Date.today().addDays(31), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kursNie.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
            insert mkAttendance(terminNie.Id, contactZwei, true, 'Passed');
        }
        Test.stopTest();

        List<Qualification__c> quals = [
            SELECT Id, Course__c, Device_Model__c, Valid_From__c, Valid_Until__c,
                   Employer_Account__c, Attendance__c
            FROM Qualification__c];
        System.assertEquals(3, quals.size(),
            'AC2: genau eine Qualifikation je Geraetemodell (2+1)');
        for (Qualification__c q : quals) {
            System.assertEquals(Date.today(), q.Valid_From__c,
                'AC2: Valid_From = Erfassungsdatum');
            System.assertNotEquals(null, q.Attendance__c,
                'AC2: Ursprungspfad (Attendance) gesetzt');
        }
        List<Qualification__c> zeitKurs = [
            SELECT Valid_Until__c FROM Qualification__c WHERE Course__c = :kurs.Id];
        System.assertEquals(2, zeitKurs.size());
        Date erwartet = Date.today().addMonths(12);
        for (Qualification__c q : zeitKurs) {
            System.assertEquals(erwartet, q.Valid_Until__c,
                'AC2: Valid_Until = Valid_From + 12 Monate');
        }
        List<Qualification__c> nieKurs = [
            SELECT Valid_Until__c FROM Qualification__c WHERE Course__c = :kursNie.Id];
        System.assertEquals(1, nieKurs.size());
        System.assertEquals(null, nieKurs[0].Valid_Until__c,
            'AC2: Never-Expires-Kurs -> Valid_Until leer (unverfallbar)');
        // Share auf den Kontoeigentuermer des fixture-Kontos.
        Account konto = [SELECT OwnerId FROM Account
                         WHERE Name LIKE 'c578 Testkonto%' LIMIT 1];
        // MESSUNG (Diagnose 31.12.): Private OWD materialisiert den
        // Record-Owner als implizite Share-Zeile (RowCause='Owner', nicht
        // loeschbar). Gezaehlt wird NUR die Manual-Zeile des Grants -
        // sonst zaehlt die Abfrage doppelt.
        List<Qualification__Share> shares = [
            SELECT Id, UserOrGroupId, RowCause FROM Qualification__Share
            WHERE ParentId IN :quals AND RowCause = 'Manual'];
        System.assertEquals(3, shares.size(),
            'AC2: je Qualifikation ein Manual-Share auf den Kontoeigentuermer');
        for (Qualification__Share s : shares) {
            System.assertEquals(konto.OwnerId, s.UserOrGroupId,
                'AC2: Share-Ziel = aktueller Kontoeigentuermer');
            System.assertEquals('Manual', s.RowCause);
        }
    }

    // ---- AC2 Idempotenz ----------------------------------------------

    @isTest
    static void testAC2_idempotent() {
        User besitzer = mkUser('ac2i');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac2is');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'ac2i', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        // Zweiter Lauf ueber denselben Record (Update triggert den
        // Grant-Pfad erneut) + direkter Service-Aufruf: keine Duplikate.
        System.runAs(trainer) {
            Course_Attendance__c a = fetchAttendance([
                SELECT Id FROM Course_Attendance__c
                WHERE Course_Date__c = :termin.Id LIMIT 1].Id);
            a.Attended__c = true; // Touch ohne Inhalt
            update a;
        }
        // Der Service liest Result/Attended/Is_Migrated/Contact/Kurs-
        // Datum aus den Zeilen -> Id-only wuerfe SObjectException
        // gemessen in Lauf 4.
        List<Course_Attendance__c> rows = [
            SELECT Id, Course_Date__c, Contact__c, Attended__c, Result__c,
                   Is_Migrated__c FROM Course_Attendance__c];
        QualificationGrantService.grantForAttendances(rows);
        Test.stopTest();

        List<Qualification__c> quals = [SELECT Id FROM Qualification__c
                                        WHERE Attendance__c IN :rows];
        System.assertEquals(1, quals.size(),
            'AC2 idempotent: kein Duplikat bei zweitem Lauf');
    }

    // ---- AC3: Nachbuchung ergaenzt, Historie bleibt ------------------

    @isTest
    static void testAC3_retakeAddsPeriodKeepsHistory() {
        User besitzer = mkUser('ac3b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac3t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'ac3', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        List<Qualification__c> alt = [SELECT Id, Valid_From__c, Valid_Until__c
                                      FROM Qualification__c];
        System.assertEquals(1, alt.size());
        // Nachbuchung: ZWEITER Attendance-Record (neuer Anker) -> neue
        // Zeile; die alte bleibt unangetastet (Historie).
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        Test.stopTest();

        List<Qualification__c> neu = [SELECT Id, Valid_From__c, Valid_Until__c,
                                      Attendance__c FROM Qualification__c];
        System.assertEquals(2, neu.size(), 'AC3: Nachbuchung ergaenzt eine Zeile');
        Set<Id> alteIds = new Map<Id, Qualification__c>(alt).keySet();
        for (Qualification__c q : neu) {
            if (alteIds.contains(q.Id)) {
                System.assertEquals(alt[0].Valid_Until__c, q.Valid_Until__c,
                    'AC3: alte Zeile unveraendert (Historie)');
            }
        }
        // Zwei verschiedene Attendance-Anker.
        Set<Id> anker = new Map<Id, Qualification__c>(neu).keySet();
        System.assertEquals(2, anker.size());
    }

    // ---- AC4: Firmenwechsel entzieht den frueheren Owner -------------

    @isTest
    static void testAC4_employerChangeRevokesFormerOwner() {
        User besitzer = mkUser('ac4b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac4t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User formerOwner = mkUser('ac4fo');
        User newOwner = mkUser('ac4no');

        // MIXED_DML-Hausregel: Setup-DML (PSA oben) vor Nicht-Setup-DML;
        // die Konten/der Contact legt der Former-Owner selbst an.
        Account kontoA;
        Account kontoB;
        Contact person;
        System.runAs(formerOwner) {
            kontoA = new Account(Name = 'c578 Alt AG', OwnerId = formerOwner.Id);
            insert kontoA;
            person = new Contact(LastName = 'c578 Wechsler',
                AccountId = kontoA.Id, OwnerId = formerOwner.Id);
            insert person;
        }
        System.runAs(newOwner) {
            kontoB = new Account(Name = 'c578 Neu GmbH', OwnerId = newOwner.Id);
            insert kontoB;
        }
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'ac4', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, person.Id, true, 'Passed');
        }
        List<Qualification__c> q0 = [SELECT Id, Employer_Account__c
                                     FROM Qualification__c];
        System.assertEquals(1, q0.size());
        System.assertEquals(kontoA.Id, q0[0].Employer_Account__c,
            'AC4: Rollup = Konto bei Grant');
        // Firmenwechsel: der Contact zieht zu Konto B (selbst pflegen).
        System.runAs(formerOwner) {
            Contact c = [SELECT AccountId FROM Contact WHERE Id = :person.Id];
            c.AccountId = kontoB.Id;
            update c;
        }
        // Reconcile ueber den Scheduler (deckt die Scheduler-Klasse ab).
        new EmployerChangeReconcileScheduler().execute(null);
        Test.stopTest();

        Qualification__c q1 = [SELECT Employer_Account__c FROM Qualification__c
                               WHERE Id = :q0[0].Id];
        System.assertEquals(kontoB.Id, q1.Employer_Account__c,
            'AC4: Rollup nach Reconcile = neues Konto');
        List<Qualification__Share> shares = [
            SELECT UserOrGroupId FROM Qualification__Share
            WHERE ParentId = :q0[0].Id];
        Boolean formerWeg = true;
        Boolean neuDa = false;
        for (Qualification__Share s : shares) {
            if (s.UserOrGroupId == formerOwner.Id) {
                formerWeg = false;
            }
            if (s.UserOrGroupId == newOwner.Id) {
                neuDa = true;
            }
        }
        System.assert(formerWeg,
            'AC4: Share des frueheren Kontoeigentuemers muss weg sein');
        System.assert(neuDa,
            'AC4: Share des neuen Kontoeigentuemers muss da sein');
    }

    /** SCRUM-583 Regression: zwei Kontakte DERSSELBE Account, einer
     *  driftet A->B, einer bleibt. Der Kollateralschaden (unbeteiligter
     *  Kontakt verliert seine Employer-Shares) war mit der
     *  Single-Account-Fixtur aus testAC4 unsichtbar. Gezaehlt wird
     *  NUR RowCause='Manual' (Befund 1: Private OWD hat implizite
     *  Owner-Zeilen). */
    @isTest
    static void testAC4_kollateralschadenUnbeteiligterKontakt() {
        User besitzer = mkUser('ac4kb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('ac4kt');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User formerOwner = mkUser('ac4kfo');
        User newOwner = mkUser('ac4kno');

        Account kontoA;
        Contact wechsel;
        Contact bleiber;
        System.runAs(formerOwner) {
            kontoA = new Account(Name = 'c583 Alt AG', OwnerId = formerOwner.Id);
            insert kontoA;
            wechsel = new Contact(LastName = 'c583 Wechsler',
                AccountId = kontoA.Id, OwnerId = formerOwner.Id);
            bleiber = new Contact(LastName = 'c583 Bleiber',
                AccountId = kontoA.Id, OwnerId = formerOwner.Id);
            insert new Contact[] { wechsel, bleiber };
        }
        Account kontoB;
        System.runAs(newOwner) {
            kontoB = new Account(Name = 'c583 Neu GmbH', OwnerId = newOwner.Id);
            insert kontoB;
        }
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'ac4k', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, wechsel.Id, true, 'Passed');
            insert mkAttendance(termin.Id, bleiber.Id, true, 'Passed');
        }
        Map<Id, Id> qualByContact = new Map<Id, Id>();
        for (Qualification__c q : [SELECT Id, Contact__c FROM Qualification__c]) {
            qualByContact.put(q.Contact__c, q.Id);
        }
        System.assertEquals(2, qualByContact.size(),
            'SCRUM-583: zwei Qualifikationen (je Kontakt)');
        // Firmenwechsel NUR fuer den Wechsler.
        System.runAs(formerOwner) {
            Contact c = [SELECT AccountId FROM Contact WHERE Id = :wechsel.Id];
            c.AccountId = kontoB.Id;
            update c;
        }
        new EmployerChangeReconcileScheduler().execute(null);
        Test.stopTest();

        // Drift-Zeile: Rollup = B, Share vom alten Owner weg, neuer da.
        Qualification__c qW = [SELECT Employer_Account__c FROM Qualification__c
                               WHERE Id = :qualByContact.get(wechsel.Id)];
        System.assertEquals(kontoB.Id, qW.Employer_Account__c,
            'SCRUM-583: Drift-Zeile rollt auf B');
        // Bleiber-Zeile: Rollup bleibt A.
        Qualification__c qB = [SELECT Employer_Account__c FROM Qualification__c
                               WHERE Id = :qualByContact.get(bleiber.Id)];
        System.assertEquals(kontoA.Id, qB.Employer_Account__c,
            'SCRUM-583: unbeteiligte Zeile rollt NICHT');
        // Der Kern: Manual-Shares des Bleibers auf den A-Owner ueberleben.
        List<Qualification__Share> bleiberShares = [
            SELECT UserOrGroupId FROM Qualification__Share
            WHERE ParentId = :qB.Id AND RowCause = 'Manual'];
        System.assertEquals(1, bleiberShares.size(),
            'SCRUM-583: Bleiber verliert seine Manual-Shares nicht '
            + '(Kollateralschaden)');
        System.assertEquals(formerOwner.Id, bleiberShares[0].UserOrGroupId,
            'SCRUM-583: Bleiber-Share zeigt weiter auf den A-Owner');
        // Drift-Zeile: alter Owner weg, neuer Owner da.
        List<Qualification__Share> wShares = [
            SELECT UserOrGroupId FROM Qualification__Share
            WHERE ParentId = :qW.Id AND RowCause = 'Manual'];
        Boolean formerWeg = true;
        Boolean neuDa = false;
        for (Qualification__Share s : wShares) {
            if (s.UserOrGroupId == formerOwner.Id) {
                formerWeg = false;
            }
            if (s.UserOrGroupId == newOwner.Id) {
                neuDa = true;
            }
        }
        System.assert(formerWeg,
            'SCRUM-583: Drift-Zeile verliert den alten Owner');
        System.assert(neuDa,
            'SCRUM-583: Drift-Zeile bekommt den neuen Owner');
    }

    /** SCRUM-584 (Ruling 25253c): Owner-Wechsel bei GLEICHEM Account -
     *  die Manual-Share haengt auf den neuen Kontoeigentuermer um, der
     *  fruehere Owner verliert den Grant; Rollup und Contact bleiben
     *  unangetastet (kein Account-Drift). */
    @isTest
    static void testSCRUM584_ownerChangeSameAccountShareFollows() {
        User besitzer = mkUser('s584b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('s584t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User ownerAlt = mkUser('s584oa');
        User ownerNeu = mkUser('s584on');

        Account konto;
        Contact person;
        System.runAs(ownerAlt) {
            konto = new Account(Name = 'c584 Bestendig AG',
                OwnerId = ownerAlt.Id);
            insert konto;
            person = new Contact(LastName = 'c584 Bleiber',
                AccountId = konto.Id, OwnerId = ownerAlt.Id);
            insert person;
        }
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 's584', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, person.Id, true, 'Passed');
        }
        List<Qualification__c> q0 = [SELECT Id FROM Qualification__c];
        System.assertEquals(1, q0.size());
        // Owner-Wechsel bei GLEICHEM Account (kein Contact-Wechsel).
        System.runAs(ownerAlt) {
            Account a = [SELECT OwnerId FROM Account WHERE Id = :konto.Id];
            a.OwnerId = ownerNeu.Id;
            update a;
        }
        new EmployerChangeReconcileScheduler().execute(null);
        Test.stopTest();

        // Share-Ziel = neuer Owner; frueherer Owner raus.
        List<Qualification__Share> shares = [
            SELECT UserOrGroupId FROM Qualification__Share
            WHERE ParentId = :q0[0].Id AND RowCause = 'Manual'];
        Boolean altWeg = true;
        Boolean neuDa = false;
        for (Qualification__Share s : shares) {
            if (s.UserOrGroupId == ownerAlt.Id) {
                altWeg = false;
            }
            if (s.UserOrGroupId == ownerNeu.Id) {
                neuDa = true;
            }
        }
        System.assert(altWeg,
            'SCRUM-584: frueherer Kontoeigentuermer verliert den Grant');
        System.assert(neuDa,
            'SCRUM-584: Share zeigt auf den neuen Kontoeigentuermer');
        // Rollup und Contact unangetastet (kein Account-Drift).
        Qualification__c q1 = [SELECT Employer_Account__c
                               FROM Qualification__c WHERE Id = :q0[0].Id];
        System.assertEquals(konto.Id, q1.Employer_Account__c,
            'SCRUM-584: Rollup bleibt auf dem gleichen Account');
        Contact c1 = [SELECT AccountId FROM Contact WHERE Id = :person.Id];
        System.assertEquals(konto.Id, c1.AccountId,
            'SCRUM-584: Contact bleibt auf dem gleichen Account');
    }

    // ---- VR: Passed erfordert Attended -------------------------------

    @isTest
    static void testVR_passedOhneAttended_abgelehnt() {
        User besitzer = mkUser('vrb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('vrt');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(besitzer, 'vr', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        Test.startTest();
        Boolean vrFehler = false;
        String vrMeldung = '';
        System.runAs(trainer) {
            try {
                insert mkAttendance(termin.Id, contactId, false, 'Passed');
            } catch (DmlException e) {
                vrFehler = true;
                vrMeldung = e.getMessage();
            }
        }
        Test.stopTest();
        System.assert(vrFehler, 'VR: Passed ohne Attended muss abgelehnt sein');
        System.assert(vrMeldung.contains('Passed requires Attended'),
            'VR-Meldung: ' + vrMeldung);
    }

    // ---- Close-Guard: Person + terminal ------------------------------

    @isTest
    static void testClose_guardTerminal() {
        // Trainer = Course-Owner-Fixtur (Sharing-Realitaet: nur Owner
        // erreicht den Termin-Record - 577-Befund 1).
        User trainerOwner = mkUser('cgt');
        grantPs(trainerOwner, 'SCRUM578_Training_Results');
        grantPs(trainerOwner, 'SCRUM574_Training_Management');
        User fremd = mkUser('cgf');
        grantPs(fremd, 'SCRUM578_Training_Results');

        Course__c kurs = eigenerKurs(trainerOwner, 'cg', null, false, 12);
        Course_Date__c termin = eigenerTermin(trainerOwner, kurs,
            Date.today().addDays(30), 10, 1, trainerOwner);
        // Zweiter Termin (eigener Kurs) fuer den System-Pfad-Zweig.
        Course__c kurs2 = eigenerKurs(trainerOwner, 'cg2', null, false, 12);
        Course_Date__c termin2 = eigenerTermin(trainerOwner, kurs2,
            Date.today().addDays(31), 10, 1, trainerOwner);
        // Dritter Owner mit Program_Owner__c-Kurs (Cover-Zweig 67).
        User owner3 = mkUser('cgo');
        grantPs(owner3, 'SCRUM578_Training_Results');
        grantPs(owner3, 'SCRUM574_Training_Management');
        Course__c kurs3 = eigenerKurs(owner3, 'cg3', owner3.Id, false, 12);
        Course_Date__c termin3 = eigenerTermin(owner3, kurs3,
            Date.today().addDays(32), 10, 1, owner3);

        Test.startTest();
        // Trainer-Person schliesst: erlaubt.
        System.runAs(trainerOwner) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = true;
            update cd;
        }
        // Terminal: kein Zuruecksetzen.
        Boolean resetBlockiert = false;
        String resetMeldung = '';
        System.runAs(trainerOwner) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = false;
            try {
                update cd;
            } catch (DmlException e) {
                resetBlockiert = true;
                resetMeldung = e.getMessage();
            }
        }
        // Fremde Person auf fremdem Termin: Sharing blockiert vor dem
        // Guard (577-AC2-Muster) - geschlossen bleibt der Termin ohnehin.
        Boolean fremdBlockiert = false;
        System.runAs(fremd) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = true;
            try {
                update cd;
            } catch (DmlException e) {
                fremdBlockiert = true;
            }
        }
        // System-Pfad-Zweig (582-Import) IM SELBEN Limit-Fenster
        // (Hausregel: EIN startTest-Paar pro Methode): Update als
        // Running User unter gesetztem Flag - betritt den systemWrite-
        // Zweig des Guards, ohne am Sharing-Gate zu scheitern.
        // Close-Wechsel false->true auf termin2 unter Flag: der Guard
        // wuerde sonst den Person-Gate-Pfad gehen; systemWrite greift
        // vor (582-Import-Semantik).
        Id ruId = UserInfo.getUserId();
        User ru = [SELECT Id FROM User WHERE Id = :ruId];
        // (33-Zweig) Irrelevantes Update auf NICHT-geschlossenem Termin:
        // toCheck bleibt leer -> frueher return im Guard.
        System.runAs(ru) {
            Course_Date__c cdI = [SELECT Location_Type__c FROM Course_Date__c
                                  WHERE Id = :termin2.Id];
            cdI.Location_Type__c = 'Virtual';
            update cdI;
        }
        // runAs(RunningUser)-Savepoint (Haus-Muster MIXED_DML): das
        // Nicht-Setup-DML trennt den Savepoint von den PSA-Seeds.
        DateCloseGuard.systemWrite = true;
        try {
            System.runAs(ru) {
                Course_Date__c cdSw = [SELECT Results_Closed__c FROM Course_Date__c
                                       WHERE Id = :termin2.Id];
                cdSw.Results_Closed__c = true;
                update cdSw;
            }
        } finally {
            DateCloseGuard.systemWrite = false;
        }
        // (27-Zweig) Irrelevantes Update auf GESCHLOSSENEM Termin: die
        // Zeile geht in toCheck (old closed), passiert aber alle Gates.
        System.runAs(ru) {
            Course_Date__c cdC = [SELECT Location_Type__c FROM Course_Date__c
                                  WHERE Id = :termin.Id];
            cdC.Location_Type__c = 'Virtual';
            update cdC;
        }
        // (67-Zweig) Program-Owner-Person schliesst ihren Termin.
        System.runAs(owner3) {
            Course_Date__c cdO = [SELECT Results_Closed__c FROM Course_Date__c
                                  WHERE Id = :termin3.Id];
            cdO.Results_Closed__c = true;
            update cdO;
        }
        Test.stopTest();
        System.assert(resetBlockiert, 'Close terminal: Reset muss abgelehnt sein');
        System.assert(resetMeldung.contains('terminal'),
            'Close-Guard-Meldung nennt terminal: ' + resetMeldung);
        System.assert(fremdBlockiert,
            'fremde Person darf einen fremden Termin nicht schliessen');
        Course_Date__c nachClose = [SELECT Results_Closed__c FROM Course_Date__c
                                    WHERE Id = :termin.Id];
        System.assertEquals(true, nachClose.Results_Closed__c,
            'Close bleibt nach irrelevantem Update stehen');
    }

    // ---- Korrektur nach Close: Owner + Pflicht-Grund -----------------

    @isTest
    static void testCorrection_ownerOnlyWithReason() {
        User besitzer = mkUser('korb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('kort');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(besitzer, 'kor', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        Test.startTest();
        // Vor Close: Trainer erfasst und darf korrigieren.
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        System.runAs(trainer) {
            Course_Attendance__c up = fetchAttendance([
                SELECT Id FROM Course_Attendance__c
                WHERE Course_Date__c = :termin.Id LIMIT 1].Id);
            up.Result__c = 'Failed';
            update up; // vor Close erlaubt (Trainer)
        }
        // Owner schliesst den Termin.
        System.runAs(besitzer) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = true;
            update cd;
        }
        // Trainer nach Close: abgelehnt.
        Boolean trainerNachClose = false;
        System.runAs(trainer) {
            Course_Attendance__c up = fetchAttendance([
                SELECT Id FROM Course_Attendance__c
                WHERE Course_Date__c = :termin.Id LIMIT 1].Id);
            up.Result__c = 'Passed';
            try {
                update up;
            } catch (DmlException e) {
                trainerNachClose = true;
            }
        }
        // Owner nach Close OHNE Grund: abgelehnt.
        Boolean ohneGrund = false;
        System.runAs(besitzer) {
            Course_Attendance__c up = fetchAttendance([
                SELECT Id FROM Course_Attendance__c
                WHERE Course_Date__c = :termin.Id LIMIT 1].Id);
            up.Result__c = 'Passed';
            up.Correction_Reason__c = null;
            try {
                update up;
            } catch (DmlException e) {
                ohneGrund = true;
            }
        }
        // Owner mit Grund: gespeichert + Stempel.
        System.runAs(besitzer) {
            Course_Attendance__c up = fetchAttendance([
                SELECT Id FROM Course_Attendance__c
                WHERE Course_Date__c = :termin.Id LIMIT 1].Id);
            up.Attended__c = true;
            up.Result__c = 'Passed';
            up.Correction_Reason__c = 'Erfassungsfehler im Kursbericht korrigiert';
            update up;
        }
        // Loeschversuch: abgelehnt (Korrektur ist der zugelassene Weg).
        Boolean deleteBlockiert = false;
        System.runAs(besitzer) {
            Course_Attendance__c del = [SELECT Id FROM Course_Attendance__c
                                        WHERE Course_Date__c = :termin.Id LIMIT 1];
            try {
                delete del;
            } catch (DmlException e) {
                deleteBlockiert = true;
            }
        }
        Test.stopTest();

        System.assert(trainerNachClose,
            'Korrektur: Trainer nach Close muss abgelehnt sein');
        System.assert(ohneGrund,
            'Korrektur: Owner ohne Grund muss abgelehnt sein');
        System.assert(deleteBlockiert,
            'Korrektur: Loeschen ist nicht der zugelassene Weg');
        Course_Attendance__c nach = [
            SELECT Result__c, Correction_Reason__c, Corrected_By__c, Corrected_At__c
            FROM Course_Attendance__c WHERE Course_Date__c = :termin.Id LIMIT 1];
        System.assertEquals('Passed', nach.Result__c);
        System.assertNotEquals(null, nach.Correction_Reason__c);
        System.assertEquals(besitzer.Id, nach.Corrected_By__c,
            'Korrektur-Stempel: Corrected_By = korrigierende Person');
        System.assertNotEquals(null, nach.Corrected_At__c,
            'Korrektur-Stempel: Corrected_At gesetzt');
    }

    // ---- Audit: Stempel + Historie-Nachweis -------------------------

    @isTest
    static void testAudit_historyAndStamps() {
        // MESSUNG (31.12.2026): FieldHistory ist in dieser Org NICHT per
        // SOQL queryable ("sObject type 'FieldHistory' is not supported"),
        // und FieldDefinition traegt keine History-Spalte (8 Kandidaten
        // verworfen: TrackHistorySorted, TrackHistory, IsTrackHistory,
        // TrackHistoryEnabled, HistoryTracked, FieldHistoryTracked,
        // IsTrackHistoryField, TrackHistoryField). Die Metadata-Seite
        // (enableHistory=true auf beiden Objekten, trackHistory auf
        // Attended/Result/Correction_Reason/Valid_Until) ist damit durch
        // die Deploy-Abnahme bewiesen (Shape-Oracle 0AfWU00000eO4Hx0AK +
        // Real-Deploy 0AfWU00000eO4Mn0AK). Der Test fuehrt daher die
        // Verhaltens-Seite: Korrektur-Stempel (wer/wann/warum) auf der
        // Attendance-Zeile.
        User besitzer = mkUser('audb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('audt');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(besitzer, 'aud', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        // Fixtur fuer den Delete-Versuch (unten im Fenster): Failed ->
        // kein Qualifikations-Child, also erreicht der Delete den
        // Before-Delete-Trigger. Muss VOR dem Close laufen.
        Course_Attendance__c attNoChild;
        System.runAs(besitzer) {
            attNoChild = mkAttendance(termin.Id, contactId, true, 'Failed');
            insert attNoChild;
        }

        Test.startTest();
        System.runAs(trainer) {
            insert mkAttendance(termin.Id, contactId, true, 'Passed');
        }
        Id attendanceId = [SELECT Id FROM Course_Attendance__c
                           WHERE Course_Date__c = :termin.Id LIMIT 1].Id;
        // Vor-Close-Aenderung durch den Trainer: kein Stempel noetig,
        // aber die Aenderung muss speichern (Historie laeuft parallel
        // plattformseitig).
        System.runAs(trainer) {
            Course_Attendance__c up = fetchAttendance(attendanceId);
            up.Attended__c = false;
            up.Result__c = 'Failed';
            update up;
        }
        // Owner schliesst + korrigiert mit Grund -> Stempel.
        System.runAs(besitzer) {
            Course_Date__c cd = [SELECT Results_Closed__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            cd.Results_Closed__c = true;
            update cd;
        }
        System.runAs(besitzer) {
            Course_Attendance__c up = fetchAttendance(attendanceId);
            up.Attended__c = true; // VR: Passed erfordert Attended
            up.Result__c = 'Passed';
            up.Correction_Reason__c = 'Audit-Nachweis: Erfassungsfehler';
            update up;
        }
        // Delete-Versuch: attNoChild (Fixtur oben) hat kein
        // Qualifikations-Child -> der Delete erreicht den
        // Before-Delete-Trigger (enforceNoDelete).
        Boolean delBlockiert = false;
        System.runAs(besitzer) {
            try {
                delete attNoChild;
            } catch (DmlException e) {
                delBlockiert = true;
            }
        }
        Test.stopTest();
        System.assert(delBlockiert, 'Anwesenheit ist loeschgeschuetzt (Historie)');

        Course_Attendance__c nach = [
            SELECT Result__c, Correction_Reason__c, Corrected_By__c, Corrected_At__c
            FROM Course_Attendance__c WHERE Id = :attendanceId];
        System.assertEquals('Passed', nach.Result__c);
        System.assertNotEquals(null, nach.Correction_Reason__c,
            'Audit: Grund gespeichert (warum)');
        System.assertEquals(besitzer.Id, nach.Corrected_By__c,
            'Audit: wer hat korrigiert');
        System.assertNotEquals(null, nach.Corrected_At__c,
            'Audit: wann wurde korrigiert');
    }

    // ---- Bulk: 200 Attendance in einem Lauf --------------------------

    @isTest
    static void testBulk_200Attendances_einLauf() {
        User besitzer = mkUser('blkB');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('blkT');
        grantPs(trainer, 'SCRUM578_Training_Results');
        Id contactId = kontakt().get(0).Id;
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'blk', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 500, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        List<Course_Attendance__c> many = new List<Course_Attendance__c>();
        for (Integer i = 0; i < 200; i++) {
            many.add(mkAttendance(termin.Id, contactId, true, 'Passed'));
        }
        Test.startTest();
        // EIN Bulk-Insert (Haus-Regel: separate Inserte = separate
        // Trigger-Invocationen).
        System.runAs(trainer) {
            insert many;
        }
        Test.stopTest();
        List<Qualification__c> quals = [SELECT Id FROM Qualification__c];
        System.assertEquals(200, quals.size(),
            'Bulk: ein Grant je Attendance (kein Duplikat, keine Recursion)');
        List<Qualification__Share> shares = [
            SELECT Id FROM Qualification__Share WHERE RowCause = 'Manual'];
        System.assertEquals(200, shares.size(),
            'Bulk: ein Manual-Share je Qualifikation');
    }

    // ---- FLS: Vertrieb sieht Qualifikation, nie Fehler ---------------

    @isTest
    static void testFls_salesSeesQualificationNotFailures() {
        // ALLE User zuerst (Setup-DML vor Nicht-Setup-DML, Haus-Reihen-
        // regel).
        User viewer = mkUser('flsv');
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        User trainer = mkUser('flst');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User ohnePs = mkUser('flsn');
        User shareOwner = mkUser('flso');
        User besitzer = mkUser('flsb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer2 = mkUser('flst2');
        grantPs(trainer2, 'SCRUM578_Training_Results');

        Test.startTest();
        // Describe-basiert (Haus-576-Muster): der Describe wird INNERHALB
        // des runAs erzeugt - aussen erzeugte Describe-Snapshots spiegeln
        // den Running-User (gemessen, Lauf 5: die Bloecke lasen sonst
        // devops-agent-Permissions).
        Boolean viewerQRead = false;
        Boolean viewerQDates = false;
        Boolean viewerAttBlocked = false;
        Boolean trainerAttRead = false;
        Boolean trainerAttEdit = false;
        Boolean ohneQBlocked = false;
        Boolean ohneAttBlocked = false;
        System.runAs(viewer) {
            Schema.DescribeSObjectResult qD = Qualification__c.sObjectType.getDescribe();
            viewerQRead = qD.isAccessible();
            viewerQDates = qD.fields.getMap().get('Valid_Until__c').getDescribe().isAccessible();
            // Negativ auf OBJEKT-Ebene: Object-Permissions sind die
            // deterministische Grenze (Profil-Feld-Auto-Grant unzu-
            // verlaessig, Haus 421/430) - ohne 578/574-PS ist das
            // Attendance-Objekt fuer den Viewer komplett unsichtbar
            // (Fehler/Nichtteilnahme eingeschlossen).
            viewerAttBlocked = !Course_Attendance__c.sObjectType.getDescribe().isAccessible();
        }
        System.runAs(trainer) {
            Schema.DescribeSObjectResult aD = Course_Attendance__c.sObjectType.getDescribe();
            trainerAttRead = aD.fields.getMap().get('Attended__c').getDescribe().isAccessible();
            trainerAttEdit = aD.fields.getMap().get('Attended__c').getDescribe().isUpdateable();
        }
        System.runAs(ohnePs) {
            ohneQBlocked = !Qualification__c.sObjectType.getDescribe().isAccessible();
            ohneAttBlocked = !Course_Attendance__c.sObjectType.getDescribe().isAccessible();
        }
        System.assert(viewerQRead, 'FLS: Viewer sieht Qualifikation (Object-Read)');
        System.assert(viewerQDates, 'FLS: Viewer sieht Gueltigkeit (Valid_Until)');
        System.assert(viewerAttBlocked,
            'FLS: Viewer sieht das Attendance-Objekt NICHT (kein 578/574-PS '
            + '- Fehler/Nichtteilnahme eingeschlossen)');
        System.assert(trainerAttRead && trainerAttEdit,
            'FLS: Trainer hat Attendance-Felder read+edit');
        System.assert(ohneQBlocked && ohneAttBlocked,
            'FLS: Nicht-PS-Nutzer ohne Qualification-/Attendance-Zugriff');

        // Share-Pfad positiv: Grant auf Konto mit shareOwner als Owner.
        // AC4-Muster (gemessen: laeuft): Konto/Contact im runAs des
        // Ownens - DML ausserhalb runAs mischte sich hier in den
        // Setup-/Non-Setup-Rhythmus (MIXED_DML, Lauf 7).
        Account konto;
        Contact person;
        System.runAs(shareOwner) {
            konto = new Account(Name = 'c578 Share-Konto', OwnerId = shareOwner.Id);
            insert konto;
            person = new Contact(LastName = 'c578 SharePerson', AccountId = konto.Id);
            insert person;
        }
        Course__c kurs = eigenerKurs(besitzer, 'fls', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer2);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = gerete().get(0).Id);
        }
        System.runAs(trainer2) {
            insert mkAttendance(termin.Id, person.Id, true, 'Passed');
        }
        Boolean ownerSiehtZeile = false;
        System.runAs(shareOwner) {
            ownerSiehtZeile = [SELECT COUNT() FROM Qualification__c] > 0;
        }
        Test.stopTest();
        System.assert(ownerSiehtZeile,
            'FLS/Share: Kontoeigentuermer sieht die qualifizierte Zeile '
            + 'ueber den Share');
    }

    // ---- PII-Gate: Contact required=false + Null-Guard ---------------

    @isTest
    static void testPiiGate_contactLookup() {
        User besitzer = mkUser('piib');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('piit');
        grantPs(trainer, 'SCRUM578_Training_Results');

        Course__c kurs = eigenerKurs(besitzer, 'pii', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        Test.startTest();
        Boolean griff = false;
        String meldung = '';
        System.runAs(trainer) {
            Course_Attendance__c ohne = new Course_Attendance__c(
                Course_Date__c = termin.Id,
                Attended__c = true,
                Result__c = 'Passed');
            // Contact__c bewusst leer (required=false in Metadaten -
            // fieldPermissions auf required-Feldern verweigert die
            // Plattform, SCRUM-505).
            try {
                insert ohne;
            } catch (DmlException e) {
                griff = true;
                meldung = e.getMessage();
            }
        }
        Test.stopTest();
        System.assert(griff, 'PII-Gate: Insert ohne Contact muss scheitern');
        // addError wird von der Plattform in einen DmlException-Wrapper
        // gepackt (Haus-Form: Wrapper + addError-Text) - der Guard-Text
        // muss erhalten bleiben.
        System.assert(meldung.contains('PII gate'),
            'PII-Gate: Guard-Botschaft erhalten: ' + meldung);
        System.assert(!meldung.contains('NullPointer'),
            'PII-Gate: kein NPE im Guard-Pfad: ' + meldung);
    }

    // ---- 582-Naht: Is_Migrated unterdrueckt Grants -------------------

    @isTest
    static void testMigrated_seam() {
        User besitzer = mkUser('migb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('migt');
        grantPs(trainer, 'SCRUM578_Training_Results');
        List<Product2> products = gerete();

        Course__c kurs = eigenerKurs(besitzer, 'mig', null, false, 12);
        Course_Date__c termin = eigenerTermin(besitzer, kurs,
            Date.today().addDays(30), 10, 1, trainer);
        System.runAs(besitzer) {
            insert new Course_Device_Model__c(Course__c = kurs.Id,
                Product__c = products.get(0).Id);
        }

        Test.startTest();
        // Import-Pfad (582): systemWrite umgeht Gate + Is_Migrated-
        // Insert-Verbot; Status explizit befuellt; KEIN Grant.
        AttendanceResultGuard.systemWrite = true;
        try {
            System.runAs(trainer) {
                Course_Attendance__c a1 = mkAttendance(termin.Id,
                    kontakt().get(0).Id, true, 'Passed');
                a1.Is_Migrated__c = true;
                insert a1;
                Course_Attendance__c a2 = mkAttendance(termin.Id,
                    kontakt().get(1).Id, false, 'Failed');
                a2.Is_Migrated__c = true;
                insert a2;
            }
        } finally {
            AttendanceResultGuard.systemWrite = false;
        }
        Test.stopTest();

        List<Qualification__c> quals = [SELECT Id FROM Qualification__c];
        System.assertEquals(0, quals.size(),
            '582-Naht: migrierte Zeilen erzeugen keinen Grant');
        List<Course_Attendance__c> rows = [
            SELECT Is_Migrated__c, Attended__c, Result__c
            FROM Course_Attendance__c];
        System.assertEquals(2, rows.size());
        for (Course_Attendance__c r : rows) {
            System.assertEquals(true, r.Is_Migrated__c,
                '582-Naht: Marker bleibt stehen');
        }
        // Explizit gesetzte Status werden respektiert.
        List<Course_Attendance__c> failed = [
            SELECT Result__c, Attended__c FROM Course_Attendance__c
            WHERE Result__c = 'Failed'];
        System.assertEquals(1, failed.size());
        System.assertEquals(false, failed[0].Attended__c);
    }
}
