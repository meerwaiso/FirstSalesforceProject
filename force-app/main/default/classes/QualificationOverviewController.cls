/**
 * [SCRUM-580] Uebersichts-Controller fuer das LWC
 * accountQualificationOverview (ADR: LWC plus Apex-Controller statt
 * deklarativer Surface, weil 578-OWD Private Reports/Related
 * Lists/List Views blockiert).
 *
 * Scoping (AC1 + AC4-Semantik): Kontakte, deren AKTUELLER
 * Contact.AccountId gleich der angefragten Account-Id ist - Source of
 * Truth ist das Contact-Feld, nicht der Employer_Account-Rollup (der
 * darf bis 24 h laufen, 578 ehrliche Grenze). Die Uebersicht folgt
 * damit automatisch dem Firmenwechsel.
 *
 * Aktuell-Definition: je (Kontakt, Device_Model) die juengste Zeile
 * (max Valid_From; Gleichstand: letzte Id) - 578-Konvention. Aktiv =
 * Valid_Until leer (unbefristet) oder >= heute; sonst Abgelaufen.
 *
 * Zugriffs-Gate (drei Pfade, alle messbar):
 * (a) Owner-Pfad: anfragender User ist Account.OwnerId - volle Anzeige.
 * (b) FLS-Pfad: Qualification__c-Objekt-FLS im User-Kontext lesbar
 *     (575-Viewer / 574-Mgmt) - Spalten pro Feld per isAccessible
 *     gegated (Describe MUST BE INSIDE USER CONTEXT, Befund 2).
 * (c) Sonst: verweigert (leere Antwort plus Hinweistext).
 * Die Query laeuft im SYSTEM_MODE (umgeht Private OWD) - das Gate
 * sitzt IM Controller, nicht in der Query.
 *
 * 582-Naht (Uebersicht): migrierte Zeilen werden GEZEIGT (wer noch
 * gueltig ist, soll korrekt auftauchen) - die Naht trifft nur die
 * Reminder-Logik.
 */
public with sharing class QualificationOverviewController {

    public class ModelRow {
        @AuraEnabled public String modelName;
        @AuraEnabled public Integer headcount;
        @AuraEnabled public Boolean gapFlag;
        public ModelRow(String modelName, Integer headcount,
                        Boolean gapFlag) {
            this.modelName = modelName;
            this.headcount = headcount;
            this.gapFlag = gapFlag;
        }
    }

    public class PersonRow {
        @AuraEnabled public String personName;
        @AuraEnabled public String modelName;
        @AuraEnabled public String validFrom;
        @AuraEnabled public String validUntil;   // null = unbefristet
        @AuraEnabled public Boolean active;
        public PersonRow(String personName, String modelName,
                         String validFrom, String validUntil,
                         Boolean active) {
            this.personName = personName;
            this.modelName = modelName;
            this.validFrom = validFrom;
            this.validUntil = validUntil;
            this.active = active;
        }
    }

    public class Overview {
        @AuraEnabled public String status;      // OK | NO_ACCESS | ERROR
        @AuraEnabled public String message;     //Hinweis bei NO_ACCESS
        @AuraEnabled public List<ModelRow> models;
        @AuraEnabled public List<PersonRow> persons;
        public Overview() {
            this.models = new List<ModelRow>();
            this.persons = new List<PersonRow>();
        }
    }

    @AuraEnabled(cacheable=true)
    public static Overview getOverview(String accountId) {
        Overview result = new Overview();
        try {
            if (accountId == null) {
                result.status = 'NO_ACCESS';
                result.message = 'Kein Account uebergeben.';
                return result;
            }
            Id accId = accountId;
            // Pfad-Aufloesung IM User-Kontext (Befund 2: Describe
            // inside user context - der Describe wird hier erzeugt und
            // ausgewertet, nicht in einem System-Kontext).
            Account acc = [SELECT Id, OwnerId, Name FROM Account
                           WHERE Id = :accId WITH USER_MODE];
            Boolean isOwner = acc.OwnerId == UserInfo.getUserId();
            Boolean qualReadable =
                Qualification__c.sObjectType.getDescribe() .isAccessible();
            if (!isOwner && !qualReadable) {
                // (c) verweigert - keine Datenpreisgabe.
                result.status = 'NO_ACCESS';
                result.message = 'Kein Zugriff auf die '
                    + 'Qualifikationsuebersicht dieses Accounts.';
                return result;
            }
            // Spalten-Gates pro Feld (Teil-FLS sieht nur erlaubte
            // Spalten) - erneut IM User-Kontext.
            Map<String, Schema.SObjectField> fld =
                Qualification__c.sObjectType.getDescribe().fields.getMap();
            Boolean contactVisible =
                fld.get('Contact__c').getDescribe().isAccessible();
            Boolean modelVisible =
                fld.get('Device_Model__c').getDescribe().isAccessible();
            Boolean fromVisible =
                fld.get('Valid_From__c').getDescribe().isAccessible();
            Boolean untilVisible =
                fld.get('Valid_Until__c').getDescribe().isAccessible();
            // Daten im SYSTEM_MODE (umgeht Private OWD und die
            // User-FLS des anfragenden Owners - das Gate sitzt oben im
            // Controller; Scoping über das Contact-Feld (Source of
            // Truth), EIN Query.
            List<Qualification__c> rows = [
                SELECT Id, Contact__c, Contact__r.Name, Device_Model__c,
                       Device_Model__r.Name, Valid_From__c, Valid_Until__c,
                       Is_Migrated__c
                FROM Qualification__c
                WHERE Contact__r.AccountId = :accId
                WITH SYSTEM_MODE];
            Date today = Date.today();
            // Aktuell = juengste Zeile je (Kontakt, Modell): max
            // Valid_From, Gleichstand letzte Id.
            Map<String, Qualification__c> latestByKey =
                new Map<String, Qualification__c>();
            for (Qualification__c q : rows) {
                String key = q.Contact__c + '|' + q.Device_Model__c;
                Qualification__c current = latestByKey.get(key);
                if (current == null
                        || isNewer(q, current)) {
                    latestByKey.put(key, q);
                }
            }
            // Aggregation in Apex-Maps (Governor: keine SOQL in
            // Schleifen, konstant eine Query).
            Map<String, Integer> headcountByModel =
                new Map<String, Integer>();
            Map<String, Boolean> hasHistoryByModel =
                new Map<String, Boolean>();
            List<PersonRow> persons = new List<PersonRow>();
            for (Qualification__c q : rows) {
                String modelName = q.Device_Model__r != null
                    ? q.Device_Model__r.Name : null;
                if (modelName != null) {
                    if (!hasHistoryByModel.containsKey(modelName)) {
                        hasHistoryByModel.put(modelName, true);
                    }
                }
            }
            for (String key : latestByKey.keySet()) {
                Qualification__c q = latestByKey.get(key);
                String modelName = q.Device_Model__r != null
                    ? q.Device_Model__r.Name : null;
                Boolean active = q.Valid_Until__c == null
                    || q.Valid_Until__c >= today;
                if (modelName != null && active) {
                    headcountByModel.put(modelName,
                        headcountByModel.containsKey(modelName)
                        ? headcountByModel.get(modelName) + 1 : 1);
                }
                if (modelName == null) {
                    continue;
                }
                PersonRow pr = new PersonRow(
                    contactVisible && q.Contact__r != null
                        ? q.Contact__r.Name : null,
                    modelVisible ? modelName : null,
                    fromVisible && q.Valid_From__c != null
                        ? String.valueOf(q.Valid_From__c) : null,
                    untilVisible && q.Valid_Until__c != null
                        ? String.valueOf(q.Valid_Until__c) : null,
                    active);
                persons.add(pr);
            }
            List<ModelRow> models = new List<ModelRow>();
            List<String> sortedNames = new List<String>(
                hasHistoryByModel.keySet());
            sortedNames.sort();
            for (String modelName : sortedNames) {
                Integer hc = headcountByModel.containsKey(modelName)
                    ? headcountByModel.get(modelName) : 0;
                // Lücken-Flag: Historie vorhanden + 0 Aktive
                // ("any more" setzt eine fruehere Qualifikation
                // voraus - PO 25265b).
                models.add(new ModelRow(modelName, hc, hc == 0));
            }
            result.status = 'OK';
            result.models = models;
            result.persons = persons;
            return result;
        } catch (Exception e) {
            result.status = 'ERROR';
            result.message = 'Uebersicht nicht verfuegbar: '
                + e.getMessage();
            return result;
        }
    }

    /** Juenger = groesserer Valid_From; Gleichstand: hoehere Id
     *  (578-Konvention "letzte Zeile"). */
    private static Boolean isNewer(Qualification__c candidate,
                                   Qualification__c current) {
        Date cf = candidate.Valid_From__c;
        Date uf = current.Valid_From__c;
        if (cf == null && uf == null) {
            return candidate.Id > current.Id;
        }
        if (cf == null) {
            return false;
        }
        if (uf == null) {
            return true;
        }
        if (cf != uf) {
            return cf > uf;
        }
        return candidate.Id > current.Id;
    }
}
