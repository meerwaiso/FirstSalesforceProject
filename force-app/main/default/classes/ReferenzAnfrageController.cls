/**
 * [SCRUM-555] ReferenzAnfrageController — LWC-Endpunkt fuer das
 * Referenz-Panel auf der Opportunity (Haus CustomerTransferController:
 * public without sharing + statische @AuraEnabled).
 *
 * ADR-5/ADR-6: without sharing, weil die Referenzliste dem einwilligenden
 * Kunden gilt (nur markierte Accounts, keine PII-Spalten). Apex-SOQL
 * erzwingt keine FLS — das Kontakt-Daten-Gate unten ist der
 * Enforcement-Punkt fuer die PII-Zweischicht.
 */
public without sharing class ReferenzAnfrageController {

    public class RefRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String industry;
        @AuraEnabled public Boolean sameIndustry;
        @AuraEnabled public String referenzart;
        @AuraEnabled public String ownerName;
        @AuraEnabled public String gueltigBis;   // ISO 'JJJJ-MM-TT' via String.valueOf (SCRUM-558)
    }

    public class MyRequestRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String accountName;
        @AuraEnabled public String status;
        @AuraEnabled public String begruendung;
        @AuraEnabled public Boolean gespraechStattgefunden;
        @AuraEnabled public Boolean canContact;   // Zugesagt → Kontaktdaten freigegeben
    }

    public class ContactData {
        @AuraEnabled public Boolean allowed;
        @AuraEnabled public String warning;
        @AuraEnabled public String name;
        @AuraEnabled public String telefon;
        @AuraEnabled public String email;
        @AuraEnabled public String referenzart;
    }

    /** AC4: Referenzkunden mit gueltiger Zustimmung, gleiche Branche zuerst.
     *  Filter G2/G3/G4/G5 (eine Case-Aggregate-SOQL im Service);
     *  KEINE Ansprechpartner-PII in der Antwort (ADR-6). */
    @AuraEnabled
    public static Map<String, Object> getAvailableReferences(Id opportunityId) {
        Map<String, Object> result = new Map<String, Object>();
        Opportunity o = [SELECT Id, Name, AccountId, Account.Industry
                        FROM Opportunity WHERE Id = :opportunityId LIMIT 1];
        List<RefRow> rows = new List<RefRow>();
        result.put('opportunityName', o.Name);
        result.put('references', rows);
        if (o.AccountId == null) { return result; }

        List<Account> candidates = [
            SELECT Id, Name, Industry, Referenzart__c, OwnerId, Owner.Name,
                   Zustimmung_Gueltig_Bis__c, Widerruf_Am__c,
                   Referenz_Nutzungsschluessel__c, Referenz_Nutzungen_Quartal__c
            FROM Account
            WHERE Ist_Referenzkunde__c = true
        ];
        if (candidates.isEmpty()) { return result; }

        Set<Id> candIds = new Set<Id>();
        for (Account a : candidates) { candIds.add(a.Id); }
        Map<Id, Integer> highCases = ReferenzanfrageService.openHighCaseCount(candIds);

        String currentKey = ReferenzanfrageService.quarterKey(Date.today());
        String oppIndustry = o.Account != null ? o.Account.Industry : null;
        List<RefRow> sameFirst = new List<RefRow>();
        List<RefRow> otherFirst = new List<RefRow>();

        for (Account a : candidates) {
            // G2: Zustimmung gueltig
            if (a.Zustimmung_Gueltig_Bis__c == null
                    || a.Zustimmung_Gueltig_Bis__c < Date.today()) { continue; }
            // G3: Widerruf
            if (a.Widerruf_Am__c != null) { continue; }
            // G4: Quartalszaehler (Schluessel-Mismatch → 0)
            Integer used = (a.Referenz_Nutzungsschluessel__c == currentKey
                    && a.Referenz_Nutzungen_Quartal__c != null)
                    ? a.Referenz_Nutzungen_Quartal__c.intValue() : 0;
            if (used >= ReferenzanfrageService.QUARTER_LIMIT) { continue; }
            // G5: keine offene High Case (AC8)
            if (highCases.containsKey(a.Id)) { continue; }

            RefRow row = new RefRow();
            row.id = a.Id;
            row.name = a.Name;
            row.industry = a.Industry;
            row.sameIndustry = (oppIndustry != null && oppIndustry == a.Industry);
            row.referenzart = a.Referenzart__c;
            row.ownerName = (a.Owner != null) ? a.Owner.Name : null;
            // SCRUM-558: ISO-Datum als String (String.valueOf(date) gibt
            // 'JJJJ-MM-TT' — gemessen 24.12.2026 in Test-Org; Haus-Präzedenz
            // SCRUM504LastContactController). Der fruehere .format()-String
            // ('23.12.2027', lokalizaungsabhaengig) war von JS new Date()
            // nicht parsebar -> "Invalid Date" im Panel.
            row.gueltigBis = (a.Zustimmung_Gueltig_Bis__c != null)
                    ? String.valueOf(a.Zustimmung_Gueltig_Bis__c) : null;
            if (row.sameIndustry) { sameFirst.add(row); } else { otherFirst.add(row); }
        }
        sameFirst = sortByName(sameFirst);
        otherFirst = sortByName(otherFirst);
        rows.addAll(sameFirst);
        rows.addAll(otherFirst);
        return result;
    }

    /** Apex-List hat keinen Comparator (gemessen: Comparable nicht
     *  parametrisierbar, List.sort() nur natuerlich) — Insertion-Sort ueber
     *  Name; Kandidatenliste ist org-gross (~10 Accounts, gemessen 555). */
    private static List<RefRow> sortByName(List<RefRow> rows) {
        for (Integer i = 1; i < rows.size(); i++) {
            RefRow cur = rows[i];
            Integer j = i - 1;
            while (j >= 0
                    && String.valueOf(rows[j].name).compareTo(String.valueOf(cur.name)) > 0) {
                rows[j + 1] = rows[j];
                j--;
            }
            rows[j + 1] = cur;
        }
        return rows;
    }

    /** Anfrage stellen; Guard-Fehler (G1–G6) als lesbare Meldung zurueck. */
    @AuraEnabled
    public static Map<String, Object> requestReference(Id opportunityId, Id accountId) {
        Map<String, Object> result = new Map<String, Object>();
        try {
            Referenzanfrage__c r = ReferenzanfrageService.createRequest(accountId, opportunityId);
            result.put('success', true);
            result.put('message', 'Anfrage ' + r.Name + ' wurde gestellt — der Kontoinhaber '
                + 'wird benachrichtigt (Frist: 3 Werktage).');
        } catch (ReferenzanfrageService.ReferenzanfrageException e) {
            result.put('success', false);
            result.put('message', e.getMessage());
        }
        return result;
    }

    /** Eigene Anfragen je Opportunity + Status (AC5/AC9-Kontext fuer den Rep). */
    @AuraEnabled
    public static List<MyRequestRow> getMyRequests(Id opportunityId) {
        List<MyRequestRow> rows = new List<MyRequestRow>();
        for (Referenzanfrage__c r : [
                SELECT Id, Name, Account__c, Account__r.Name, Status__c,
                       Entscheidung_Begruendung__c, Gespraech_Stattgefunden__c
                FROM Referenzanfrage__c
                WHERE OwnerId = :UserInfo.getUserId() AND Opportunity__c = :opportunityId
                ORDER BY CreatedDate DESC]) {
            MyRequestRow row = new MyRequestRow();
            row.id = r.Id;
            row.name = r.Name;
            row.accountName = r.Account__r != null ? r.Account__r.Name : null;
            row.status = r.Status__c;
            row.begruendung = r.Entscheidung_Begruendung__c;
            row.gespraechStattgefunden = r.Gespraech_Stattgefunden__c;
            row.canContact = (r.Status__c == 'Zugesagt');
            rows.add(row);
        }
        return rows;
    }

    /** AC8/ADR-6: Kontaktdaten erst nach Zusage — und bei nachtraeglicher
     *  offener High Case WARNUNG statt Daten, bevor der Rep die Kontaktdaten
     *  weitergibt. Gates: Request-Owner + Status Zugesagt + G5. */
    @AuraEnabled
    public static ContactData getContactData(Id requestId) {
        ContactData out = new ContactData();
        // MINIMAL-Query VOR den Gates (nur Read-PS-sichtbare Felder): ein User
        // ohne Ansprechpartner-FLS (Read-PS alone) darf keine rohe
        // QueryException bekommen, sondern ein Gate-Statement. Gemessen im
        // Test 'fremd'-Pfad (SCRUM-555, 2026-12-23): Relationship-SOQL auf
        // Account__r.Ansprechpartner_* wirft "No such column" fuer User ohne
        // FLS — SOQL ENFORCELT FLS IM USER-KONTEXT (runAs/LWC), auch in
        // without-sharing-Klassen.
        // ZWEITER Messbefund (Probe555Share/ProbeWS, 2026-12-23): fuer User
        // OHNE Record-Zugriff (OWD Private, keine Share) liefert die
        // ohne-sharing-SOQL "List has no rows" — das without-sharing-Kennwort
        // umgeht die Zeitsicht in diesem Org-Kontext nicht zaehlbar. Catch →
        // polite Ablehnung; Existenz der Anfrage wird nicht geleakt.
        Referenzanfrage__c r;
        try {
            r = [SELECT Id, OwnerId, Status__c, Account__c
                 FROM Referenzanfrage__c
                 WHERE Id = :requestId LIMIT 1];
        } catch (QueryException qe) {
            out.allowed = false;
            out.warning = 'Anfrage nicht gefunden oder kein Zugriff.';
            return out;
        }
        // Gate 1: nur der anfragende Mitarbeiter
        if (r.OwnerId != UserInfo.getUserId()) {
            out.allowed = false;
            out.warning = 'Kontaktdaten sind nur fuer den anfragenden Mitarbeiter freigegeben.';
            return out;
        }
        // Gate 2: nur nach Zusage
        if (r.Status__c != 'Zugesagt') {
            out.allowed = false;
            out.warning = 'Kontaktdaten erst nach erteilter Zusage verfuegbar (Status: '
                + r.Status__c + ').';
            return out;
        }
        // Gate 3 (AC8): nachtraegliche offene dringende Beschwerde → Warnung
        Map<Id, Integer> highCases = ReferenzanfrageService.openHighCaseCount(
            new Set<Id>{ r.Account__c });
        if (highCases.containsKey(r.Account__c)) {
            out.allowed = false;
            out.warning = 'Offene dringende Beschwerde — Kontaktdaten nicht weitergeben.';
            return out;
        }
        out.allowed = true;
        // Voller Kontakt-Query ERST hinter allen Gates — hier ist der Aufrufer
        // der Request-Owner (haelt per Design Set-PS = Ansprechpartner-FLS).
        // Zusaetzlich FLS-Bewusstseins-Check: ohne Set-FLS sauber ablehnen
        // statt QueryException (ADR-6-Zweischicht).
        if (!Account.Ansprechpartner_Name__c.getDescribe().isAccessible()) {
            out.allowed = false;
            out.warning = 'Kontaktdaten erfordern die Freigabe SCRUM555_Referenz_Set (FLS).';
            return out;
        }
        Referenzanfrage__c full = [
            SELECT Account__r.Name, Account__r.Ansprechpartner_Name__c,
                   Account__r.Ansprechpartner_Telefon__c, Account__r.Ansprechpartner_Email__c,
                   Account__r.Referenzart__c
            FROM Referenzanfrage__c WHERE Id = :requestId LIMIT 1];
        out.name = full.Account__r != null ? full.Account__r.Ansprechpartner_Name__c : null;
        out.telefon = full.Account__r != null ? full.Account__r.Ansprechpartner_Telefon__c : null;
        out.email = full.Account__r != null ? full.Account__r.Ansprechpartner_Email__c : null;
        out.referenzart = full.Account__r != null ? full.Account__r.Referenzart__c : null;
        return out;
    }
}