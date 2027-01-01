/**
 * [SCRUM-580] Nightly Verfallserinnerung (AC2/AC3/AC4 + 582-Naht):
 * Qualifikationen mit Valid_Until im Fenster [heute, heute+3 Monate],
 * Is_Migrated__c = false (582-Naht: migrierte Historie feuert nie),
 * Expiration_Reminded__c = false. Gruppierung (Contact, Course) =
 * EINE Meldung pro Person und Kurs; Refresher-Dämpfung nur bei
 * künftiger Booked-Buchung (Waiting bewusst NICHT gedämpft, PO 25265a);
 * übersprungene Gruppen werden NICHT markiert (nächtliche
 * Re-Evaluation). Empfänger = aktueller Kontoeigentümer (AC4).
 * Cap-Default 50 Gruppen/Lauf: Marker nur für gesendete Gruppen,
 * Überlauf rutscht in den nächsten Lauf.
 *
 * Dynamic SOQL mit Bare-Date-Literal (Haus-577-Form: Arithmetic auf
 * TODAY in Dynamic SOQL refusiert, String.valueOf funktioniert).
 *
 * Org-Step: dieser Batch laeuft nie von selbst - der Scheduler-Eintrag
 * wird NICHT per Deploy angelegt (Haus 550):
 *
 *   System.schedule('SCRUM-580 QualificationExpirationWatch',
 *                   '0 15 5 * * ?',
 *                   new QualificationExpirationScheduler());
 *
 * Test-Org: Org-Step nach Absprache developer-agent. Prod-Org: bei
 * Release durch @devops-agent. OHNE diesen Schritt laeuft der Code
 * deployed, aber NIE.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
global class QualificationExpirationBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Cap: maximal so viele Gruppen werden pro Lauf versendet. */
    @TestVisible public static Integer capPerRun = 50;

    /** Fenster in Monaten (Design: drei Monate, Brief + AC2 woertlich). */
    @TestVisible public static Integer windowMonths = 3;

    // Stateful: Notices + Marker-Zeilen ueberschreiten die Chunk-
    // Grenze; Versand und Markierung gehen erst in finish() ("ein
    // Versand am Ende", Marker nur fuer tatsaechlich gesendete
    // Gruppen).
    private List<QualificationExpirationNotifier.Notice> pendingNotices =
        new List<QualificationExpirationNotifier.Notice>();
    private List<Id> rowsToMark = new List<Id>();
    private Integer sentCount = 0;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Date windowStart = Date.today();
        Date windowEnd = Date.today().addMonths(windowMonths);
        String dynQuery =
            'SELECT Id, Contact__c, Course__c, Device_Model__c, '
            + 'Valid_Until__c, Employer_Account__c '
            + 'FROM Qualification__c '
            + 'WHERE Valid_Until__c != null '
            + 'AND Valid_Until__c >= ' + String.valueOf(windowStart) + ' '
            + 'AND Valid_Until__c <= ' + String.valueOf(windowEnd) + ' '
            + 'AND Is_Migrated__c = false '
            + 'AND Expiration_Reminded__c = false';
        // unbefristet (Valid_Until leer) feuert bewusst NICHT:
        // ohne Verfallsdatum gibt es nichts zu erinnern (Design-
        // Lesart "Verfall"-Fenster; "unbefristet" ist per Definition
        // kein Verfall).
        return Database.getQueryLocator(dynQuery);
    }

    public void execute(Database.BatchableContext bc,
                        List<Qualification__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        // Gruppierung (Contact, Course) - AC2: eine Meldung pro Person
        // und Kurs, auch wenn das Kurs-Ergebnis mehrere Modell-Zeilen
        // ergibt.
        Map<String, List<Qualification__c>> groups =
            new Map<String, List<Qualification__c>>();
        Set<Id> contactIds = new Set<Id>();
        Set<Id> courseIds = new Set<Id>();
        Set<Id> modelIds = new Set<Id>();
        for (Qualification__c q : scope) {
            if (q.Contact__c == null || q.Course__c == null) {
                continue;
            }
            contactIds.add(q.Contact__c);
            courseIds.add(q.Course__c);
            if (q.Device_Model__c != null) {
                modelIds.add(q.Device_Model__c);
            }
            String key = q.Contact__c + '|' + q.Course__c;
            if (!groups.containsKey(key)) {
                groups.put(key, new List<Qualification__c>());
            }
            groups.get(key).add(q);
        }
        if (groups.isEmpty()) {
            return;
        }
        // Refresher-Dämpfung (AC3): EINE Booking-SOQL fuer alle Gruppen
        // des Chunks - Booked auf ZUKUNFTstermin desselben Kurses.
        // Waiting dämpft bewusst NICHT (PO 25265a: striktes
        // Brief-Wortlaut "already booked").
        Set<String> suppressed = new Set<String>();
        Date today = Date.today();
        for (Booking__c b : [
                SELECT Contact__c, Course_Date__r.Course__c
                FROM Booking__c
                WHERE Contact__c IN :contactIds
                  AND Course_Date__r.Course__c IN :courseIds
                  AND Status__c = 'Booked'
                  AND Course_Date__r.Date__c >= :today
                WITH SYSTEM_MODE]) {
            suppressed.add(b.Contact__c + '|' + b.Course_Date__r.Course__c);
        }
        // Aufloesungen fuer die Meldung: Kontakt (Name + Account),
        // Account (Owner), User (aktiv), Kurs (Titel), Modell (Name) -
        // je EINE SOQL pro Chunk, nie in Schleifen.
        Map<Id, Contact> contactById = new Map<Id, Contact>();
        for (Contact c : [SELECT Id, Name, AccountId FROM Contact
                          WHERE Id IN :contactIds WITH SYSTEM_MODE]) {
            contactById.put(c.Id, c);
        }
        Set<Id> accountIds = new Set<Id>();
        for (Contact c : contactById.values()) {
            if (c.AccountId != null) {
                accountIds.add(c.AccountId);
            }
        }
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        for (Account a : [SELECT Id, OwnerId FROM Account
                          WHERE Id IN :accountIds WITH SYSTEM_MODE]) {
            ownerByAccount.put(a.Id, a.OwnerId);
        }
        Set<Id> ownerIds = new Set<Id>(ownerByAccount.values());
        Set<Id> activeOwnerIds = new Set<Id>();
        for (User u : [SELECT Id FROM User
                       WHERE Id IN :ownerIds AND IsActive = true
                       WITH SYSTEM_MODE]) {
            activeOwnerIds.add(u.Id);
        }
        Map<Id, Course__c> courseById = new Map<Id, Course__c>();
        for (Course__c co : [SELECT Id, Title__c FROM Course__c
                             WHERE Id IN :courseIds WITH SYSTEM_MODE]) {
            courseById.put(co.Id, co);
        }
        Map<Id, Product2> modelById = new Map<Id, Product2>();
        for (Product2 p : [SELECT Id, Name FROM Product2
                           WHERE Id IN :modelIds WITH SYSTEM_MODE]) {
            modelById.put(p.Id, p);
        }
        // Gruppen entscheiden: gedämpft -> ueberspringen OHNE Marker;
        // sonst bis zum Cap eine Notice + Marker-Zeilen sammeln.
        for (String key : groups.keySet()) {
            if (suppressed.contains(key)) {
                continue;
            }
            if (sentCount >= capPerRun) {
                // Überlauf: kein Marker, kein Versand - der naechste
                // Lauf nimmt die Gruppe wieder auf (Fenster ist breit).
                continue;
            }
            List<Qualification__c> rows = groups.get(key);
            Qualification__c first = rows[0];
            Contact person = contactById.get(first.Contact__c);
            Id ownerId = person != null && person.AccountId != null
                ? ownerByAccount.get(person.AccountId) : null;
            if (ownerId == null || !activeOwnerIds.contains(ownerId)) {
                // AC4 ohne gueltigen Empfaenger: Log-only (577-Muster),
                // KEIN Marker - der naechste Lauf prueft erneut.
                System.debug('SCRUM-580 ExpirationBatch: group ' + key
                    + ' has no active account owner - logged, not '
                    + 'delivered, not marked.');
                continue;
            }
            Course__c course = courseById.get(first.Course__c);
            Set<String> modelNames = new Set<String>();
            Date earliest = null;
            for (Qualification__c q : rows) {
                if (q.Device_Model__c != null
                        && modelById.containsKey(q.Device_Model__c)) {
                    modelNames.add(modelById.get(q.Device_Model__c).Name);
                }
                if (q.Valid_Until__c != null
                        && (earliest == null || q.Valid_Until__c < earliest)) {
                    earliest = q.Valid_Until__c;
                }
            }
            String body = QualificationExpirationNotifier.bodyFor(
                person != null ? person.Name : null,
                course != null ? course.Title__c : null,
                String.join(new List<String>(modelNames), ', '),
                earliest != null ? String.valueOf(earliest) : null);
            pendingNotices.add(new QualificationExpirationNotifier.Notice(
                ownerId, QualificationExpirationNotifier.subjectFor(), body));
            for (Qualification__c q : rows) {
                rowsToMark.add(q.Id);
            }
            sentCount++;
        }
    }

    public void finish(Database.BatchableContext bc) {
        // EIN Versand am Ende (Design): alle Notices des Laufs.
        QualificationExpirationNotifier.send(pendingNotices);
        // Marker-DML in EINEM Schritt, SYSTEM_MODE + Static-Flag
        // (QualificationGuard.systemWrite laesst System-Schreibzuege
        // durch, Haus-576/577-Muster).
        if (!rowsToMark.isEmpty()) {
            List<Qualification__c> marks = new List<Qualification__c>();
            for (Id id : rowsToMark) {
                marks.add(new Qualification__c(
                    Id = id, Expiration_Reminded__c = true));
            }
            QualificationGuard.systemWrite = true;
            try {
                Database.update(marks, false, AccessLevel.SYSTEM_MODE);
            } finally {
                QualificationGuard.systemWrite = false;
            }
        }
    }
}
