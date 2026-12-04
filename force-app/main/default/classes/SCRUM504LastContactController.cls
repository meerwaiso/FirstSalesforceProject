/**
 * [SCRUM-504] Read-side des Last-Kontakt-Rollups für die LWCs scr504LastContact
 * (Record-Widget) und scr504AttentionList (Liste).
 *
 * with sharing (AC8): record-level access folgt dem laufenden User; die FLS-Wand
 * wird VOR der Query uber Describe-Flags geprueft (Schema...isAccessible) — ein
 * User ohne SCRUM504_LastContact-PS bekommt {status:'NO_ACCESS'} ( fuer die LWC
 * unterscheidbar von Fehler/leer), nie eine halbleere Antwort.
 *
 * Attention-Regel (eine Quelle, ADR-3 — kein Formula-/Flag-Feld):
 *   needsAttention = date == null || date < Date.today().addDays(-ATTENTION_DAYS)
 * Grenze: genau 90 Tage her = KEIN Handlungsbedarf, 91 Tage = ja. Nie-Kontaktierte
 * sind per Definition Handlungsbedarf (AC2/AC6).
 *
 * Governor: je Methode 1 SOQL (Design AC9). ISO-Datum ueber String.valueOf(Date)
 * (gibt '2026-12-04'; Date.format() ware lokalizaungsabhaengig — gemessen,
 * siehe docs/SCRUM-504-notizen-dev.md).
 *
 * @author developer-agent
 * @date 2026-12-04
 */
public with sharing class SCRUM504LastContactController {

    /** Schwelle fuer „Handlungsbedarf" (AC2) — eine Quelle fuer Widget und Liste. */
    public static final Integer ATTENTION_DAYS = 90;

    /** Kanal-Labels fuer die UI (3 feste Werte, Design #8/#9). */
    private static final Map<String, String> CHANNEL_LABELS = new Map<String, String>{
        'Call' => 'Anruf',
        'Email' => 'E-Mail',
        'Meeting' => 'Termin'
    };

    /**
     * Pre-Check (AC8): sind alle vier gelesenen Felder fuer den laufenden User
     * sichtbar? Eines false → NO_ACCESS-Wand, keine Query.
     */
    private static Boolean fieldsAccessible() {
        return Account.Last_Contact_Date__c.getDescribe().isAccessible()
            && Account.Last_Contact_Channel__c.getDescribe().isAccessible()
            && Account.Last_Contact_By__c.getDescribe().isAccessible()
            && Account.Is_Inactive__c.getDescribe().isAccessible();
    }

    /** Attention-Regel — einzige Quelle (AC2/AC6). */
    private static Boolean needsAttention(Date d) {
        return d == null || d < Date.today().addDays(-ATTENTION_DAYS);
    }

    private static String isoDate(Date d) {
        return (d == null) ? null : String.valueOf(d);
    }

    private static String channelLabel(String channel) {
        return (channel == null) ? null : CHANNEL_LABELS.get(channel);
    }

    /**
     * Widget-Daten fuer eine Account-Recordpage (Design-Interface getLastContact).
     * status: OK | NO_ACCESS | NOT_FOUND.
     */
    @AuraEnabled
    public static Map<String, Object> getLastContact(String accountId) {
        Map<String, Object> out = new Map<String, Object>();
        if (!fieldsAccessible()) {
            out.put('status', 'NO_ACCESS');
            return out;
        }
        // LIMIT-1-Einzelzuweisung wirft bei 0 Zeilen eine QueryException
        // (gemessen 2026-12-05, getLastContact_notFound) → Listenform.
        List<Account> found = [
            SELECT Id, Last_Contact_Date__c, Last_Contact_Channel__c, Last_Contact_By__c
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];
        if (found.isEmpty()) {
            out.put('status', 'NOT_FOUND');
            return out;
        }
        Account a = found[0];
        out.put('status', 'OK');
        out.put('neverContacted', a.Last_Contact_Date__c == null);
        out.put('needsAttention', needsAttention(a.Last_Contact_Date__c));
        out.put('date', isoDate(a.Last_Contact_Date__c));
        out.put('channel', a.Last_Contact_Channel__c);
        out.put('channelLabel', channelLabel(a.Last_Contact_Channel__c));
        out.put('byName', a.Last_Contact_By__c);
        return out;
    }

    /**
     * Liste „meine Kunden mit Handlungsbedarf" (Design-Interface getAttentionList).
     * Query: WHERE OwnerId = :UserInfo.getUserId() (AC5) — Is_Inactive__c (AC7) und
     * die Attention-Regel (AC2) als In-Memory-Filter, Sortierung in Apex (AC6):
     * nie-kontaktiert zuerst, dann Datum aufsteigend; Gleichstand: Name aufsteigend.
     */
    @AuraEnabled
    public static Map<String, Object> getAttentionList() {
        Map<String, Object> out = new Map<String, Object>();
        if (!fieldsAccessible()) {
            out.put('status', 'NO_ACCESS');
            return out;
        }
        List<Account> candidates = [
            SELECT Id, Name, Last_Contact_Date__c, Last_Contact_Channel__c,
                   Last_Contact_By__c, Is_Inactive__c
            FROM Account
            WHERE OwnerId = :UserInfo.getUserId()
        ];
        List<Account> rows = new List<Account>();
        for (Account a : candidates) {
            if (a.Is_Inactive__c) {
                continue; // AC7: inaktive Kunden nie in der Liste
            }
            if (!needsAttention(a.Last_Contact_Date__c)) {
                continue; // AC2: frescher Kontakt = kein Handlungsbedarf
            }
            rows.add(a);
        }
        // AC6: Insertion-Sort (kleinteilig, deterministisch): null-Datum zuerst,
        // dann Datum aufsteigend, Gleichstand Name aufsteigend.
        for (Integer i = 1; i < rows.size(); i++) {
            Account cur = rows[i];
            Integer j = i - 1;
            while (j >= 0 && rowBefore(cur, rows[j])) {
                rows[j + 1] = rows[j];
                j--;
            }
            rows[j + 1] = cur;
        }
        Date today = Date.today();
        List<Map<String, Object>> outRows = new List<Map<String, Object>>();
        for (Account a : rows) {
            Map<String, Object> r = new Map<String, Object>();
            r.put('accountId', a.Id);
            r.put('name', a.Name);
            r.put('date', isoDate(a.Last_Contact_Date__c));
            r.put('channel', a.Last_Contact_Channel__c);
            r.put('channelLabel', channelLabel(a.Last_Contact_Channel__c));
            r.put('byName', a.Last_Contact_By__c);
            r.put('daysSince', (a.Last_Contact_Date__c == null)
                ? null
                : a.Last_Contact_Date__c.daysBetween(today));
            outRows.add(r);
        }
        out.put('status', 'OK');
        out.put('count', outRows.size());
        out.put('rows', outRows);
        return out;
    }

    /**
     * Sort-Prädikat (AC6): kommt `a` vor `b`? null-Datum zuerst; beide Daten:
     * a < b (aufsteigend); Gleichstand: Name aufsteigend.
     * daysBetween-Semantik gemessen (Probe 2026-12-04): d1.daysBetween(d2) = d2 - d1,
     * therefore d.daysBetween(today) = elapsed days since d — positive daysSince.
     */
    private static Boolean rowBefore(Account a, Account b) {
        Date da = a.Last_Contact_Date__c;
        Date db = b.Last_Contact_Date__c;
        if (da == null && db != null) {
            return true;  // nie-kontaktiert zuerst
        }
        if (da != null && db == null) {
            return false;
        }
        if (da != null && db != null && da != db) {
            return da < db; // Datum aufsteigend
        }
        // Gleichstand (oder beide null): Name aufsteigend, stabil.
        return (a.Name == null ? '' : a.Name) < (b.Name == null ? '' : b.Name);
    }
}
