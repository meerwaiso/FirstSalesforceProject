/**
 * [SCRUM-555] ReferenzanfrageHandler — Trigger-Mechanik fuer Referenzanfrage__c.
 * Guards, Account-Writebacks und Notify-Enques; Fachlogik/Quellen liegen im
 * ReferenzanfrageService. EIGENE Klasse statt inlined im Trigger (Haus 509).
 *
 *CONTEXT-HINWEIS Entscheidung/Protokoll: die Guards laufen in BEFORE update
 * (addError + Setzen von Decision_By__c/Decision_Date__c auf Trigger.new ist
 * dort erst moeglich; nach Commit waere zu spaet). Der Nachweisen-Enqueue
 * (AC5 &quot;sofort informiert&quot;) laeuft in AFTER update. Beide Pfade — UI-Edit
 * und Service.decide() — laufen durch denselben Trigger (einziger
 * Enforcement-Punkt, Design § after update).
 */
public with sharing class ReferenzanfrageHandler {

    // ---------------------------------------------------------------- before insert

    public static void beforeInsert(List<Referenzanfrage__c> newList) {
        Map<Integer, String> errors = ReferenzanfrageService.validateInsert(newList);
        for (Integer i = 0; i < newList.size(); i++) {
            if (errors.containsKey(i)) {
                newList[i].addError(errors.get(i));
            }
        }
    }

    // ---------------------------------------------------------------- after insert

    public static void afterInsert(List<Referenzanfrage__c> newList) {
        // Eine SOQL je sObject-Typ je Kontext (Governor-Limits)
        Set<Id> accountIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        for (Referenzanfrage__c r : newList) {
            accountIds.add(r.Account__c);
            oppIds.add(r.Opportunity__c);
        }
        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, OwnerId, Name FROM Account WHERE Id IN :accountIds]);
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>(
            [SELECT Id, Name FROM Opportunity WHERE Id IN :oppIds]);

        // (a) Share fuer den Kontoinhaber. AccessLevel Edit statt des Design-
        // &quot;Read&quot; — DESIGN-ABWEICHUNG: ohne Edit-Share kann der Owner nicht
        // per UI-Edit entscheiden (Zusage/Ablehnung), nur sehen; Read reichte
        // fuer den Entscheidungsweg Record-Seite nicht. Der Service-Pfad
        // decide() laeuft SYSTEM_MODE und umgeht das Share-Record ohnehin.
        // SYSTEM_MODE (Haus 509 RB-3/4, 505): Mechanismus-Insert unabhaengig
        // vom FLS/Object-Recht des agierenden Reps. Probe-Punkt Pflicht.
        List<Referenzanfrage__Share> shares = new List<Referenzanfrage__Share>();
        Set<Id> sharedOwner = new Set<Id>();
        for (Referenzanfrage__c r : newList) {
            Account a = accounts.get(r.Account__c);
            if (a == null || a.OwnerId == null) { continue; }
            if (!sharedOwner.contains(a.OwnerId)) {
                sharedOwner.add(a.OwnerId);
                shares.add(ReferenzanfrageService.buildShare(r, a.OwnerId, 'Edit'));
            }
        }
        ReferenzanfrageService.insertShares(shares);

        // (b) Schaltwinkel &quot;nie angefragt&quot; = false ab erster Anfrage — pro
        // Account EINDEDupe, System-Modus (Rep hat kein Account-Edit auf fremde
        // Accounts; Haus 509 RB-4 / 521 ADR-3). Flag: der Account-Trigger
        // blockiert Systemfelder sonst als User-Edit.
        Set<Id> touched = new Set<Id>();
        List<Account> accountTouch = new List<Account>();
        for (Referenzanfrage__c r : newList) {
            if (touched.add(r.Account__c)) {
                accountTouch.add(new Account(
                    Id = r.Account__c, Noch_nicht_angefragt__c = false));
            }
        }
        if (!accountTouch.isEmpty()) {
            ReferenzanfrageService.beginSystemWrite();
            try {
                Database.update(accountTouch, false, System.AccessLevel.SYSTEM_MODE);
            } finally {
                ReferenzanfrageService.endSystemWrite();
            }
        }

        // (c) Mail an den Kontoinhaber: Entscheidungsbedarf + 3-Werktage-Frist.
        // EIN enqueueJob pro Trigger-Kontext (Haus 445/509), Payload im Job.
        List<ReferenzanfrageService.MailPayload> mails =
                new List<ReferenzanfrageService.MailPayload>();
        for (Referenzanfrage__c r : newList) {
            Account a = accounts.get(r.Account__c);
            if (a == null || a.OwnerId == null) { continue; }
            Opportunity o = opps.get(r.Opportunity__c);
            String line = ReferenzanfrageService.noticeLine(r, a, o);
            mails.add(new ReferenzanfrageService.MailPayload(a.OwnerId,
                'Referenzanfrage — Entscheidung bis in 3 Werktagen faellig',
                'Eine Anfrage auf einen Referenzkunden wartet auf deine Entscheidung. '
                + 'Nach 3 Werktagen ohne Antwort wird die Teamleitung benachrichtigt.\n\n• ' + line));
        }
        ReferenzanfrageService.notifyUsers(mails);
    }

    // ---------------------------------------------------------------- before update

    public static void beforeUpdate(Map<Id, Referenzanfrage__c> oldMap,
                                    Map<Id, Referenzanfrage__c> newMap) {
        // Kandidaten einsammeln: Entscheidung (Offen→Zugesagt/Abgelehnt) oder
        // Protokoll (Gespraech_Stattgefunden false→true)
        Set<Id> decisionIds = new Set<Id>();
        Set<Id> protocolIds = new Set<Id>();
        Set<Id> accountIds = new Set<Id>();
        for (Id id : newMap.keySet()) {
            Referenzanfrage__c n = newMap.get(id);
            Referenzanfrage__c o = oldMap.get(id);
            if (o == null) { continue; }
            if (o.Status__c == 'Offen' && n.Status__c != null && n.Status__c != 'Offen') {
                decisionIds.add(id);
                accountIds.add(n.Account__c);
            }
            if (!o.Gespraech_Stattgefunden__c && n.Gespraech_Stattgefunden__c) {
                protocolIds.add(id);
                accountIds.add(n.Account__c);
            }
        }
        if (accountIds.isEmpty()) { return; }

        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, OwnerId FROM Account WHERE Id IN :accountIds]);
        Id actor = UserInfo.getUserId();

        // Entscheidungsguard: nur Kontoinhaber, Ablehnung nur mit Begruendung;
        // Decision_By/Date setzt der Trigger (einziger Enforcement-Punkt).
        for (Id id : decisionIds) {
            Referenzanfrage__c n = newMap.get(id);
            Account a = accounts.get(n.Account__c);
            if (a == null || actor != a.OwnerId) {
                n.addError('Nur der Kontoinhaber darf die Anfrage entscheiden (AC5).');
                continue;
            }
            if (n.Status__c == 'Abgelehnt'
                    && String.isBlank(n.Entscheidung_Begruendung__c)) {
                n.addError('Eine Ablehnung erfordert eine Begruendung (ADR-7).');
                continue;
            }
            n.Decision_By__c = actor;
            n.Decision_Date__c = DateTime.now();
        }

        // Protokollguard: nur Request-Owner, nur bei Status=Zugesagt; danach
        // Account-Writeback (Zaehler + letzte Nutzung).
        Set<Id> writebackAccounts = new Set<Id>();
        for (Id id : protocolIds) {
            Referenzanfrage__c n = newMap.get(id);
            if (actor != n.OwnerId) {
                n.addError('Nur der anfragende Mitarbeiter darf das Gespraech protokollieren (AC9).');
                continue;
            }
            if (n.Status__c != 'Zugesagt') {
                n.addError('Gespraechsprotokoll nur nach erteilter Zusage (AC9).');
                continue;
            }
            writebackAccounts.add(n.Account__c);
        }
        if (writebackAccounts.isEmpty()) { return; }

        // Account-Writeback: Quartalszaehler (lazyer Reset bei Schluessel-
        // wechsel, Haus-Pattern CommissionConfigKeyHandler) + letzte Nutzung.
        // Zaehler darf >2 werden — sichtbar als &quot;uebermaessig genutzt&quot;
        // im Quartalsreport (AC11). System-Modus + Flag (Mechanismus-
        // schreibpfad, Haus 509 RB-4).
        Map<Id, Account> wbAccounts = new Map<Id, Account>(
            [SELECT Id, Referenz_Nutzungsschluessel__c, Referenz_Nutzungen_Quartal__c
             FROM Account WHERE Id IN :writebackAccounts]);
        String currentKey = ReferenzanfrageService.quarterKey(Date.today());
        List<Account> toUpdate = new List<Account>();
        for (Id accId : writebackAccounts) {
            Account a = wbAccounts.get(accId);
            if (a == null) { continue; }
            // Schluessel aus dem Gespraechsdatum (fallback: heute)
            Date usedOn = null;
            for (Id id : protocolIds) {
                Referenzanfrage__c n = newMap.get(id);
                if (n.Account__c == accId) {
                    usedOn = (n.Gespraech_Datum__c == null) ? Date.today() : n.Gespraech_Datum__c;
                    break;
                }
            }
            String usedKey = ReferenzanfrageService.quarterKey(usedOn);
            if (a.Referenz_Nutzungsschluessel__c != usedKey) {
                a.Referenz_Nutzungsschluessel__c = usedKey;
                a.Referenz_Nutzungen_Quartal__c = 0;   // lazyer Reset
            }
            Decimal cnt = (a.Referenz_Nutzungen_Quartal__c == null) ? 0 : a.Referenz_Nutzungen_Quartal__c;
            a.Referenz_Nutzungen_Quartal__c = cnt + 1;
            a.Letzte_Referenznutzung_Am__c = usedOn;
            for (Id id : protocolIds) {
                Referenzanfrage__c n = newMap.get(id);
                if (n.Account__c == accId) {
                    a.Letzte_Referenznutzung_Opportunity__c = n.Opportunity__c;
                    break;
                }
            }
            toUpdate.add(a);
        }
        if (!toUpdate.isEmpty()) {
            ReferenzanfrageService.beginSystemWrite();
            try {
                Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
            } finally {
                ReferenzanfrageService.endSystemWrite();
            }
        }
    }

    // ---------------------------------------------------------------- after update

    /** AC5: der anfragende Mitarbeiter wird ueber die Entscheidung sofort
     *  informiert — Zusage (Kontaktdaten freigegeben) oder Ablehnung mit
     *  Begruendung. Ein enqueueJob pro Kontext. */
    public static void afterUpdate(Map<Id, Referenzanfrage__c> oldMap,
                                   Map<Id, Referenzanfrage__c> newMap) {
        Set<Id> accountIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        for (Id id : newMap.keySet()) {
            if (decisionChanged(oldMap.get(id), newMap.get(id))) {
                accountIds.add(newMap.get(id).Account__c);
                oppIds.add(newMap.get(id).Opportunity__c);
            }
        }
        if (accountIds.isEmpty()) { return; }

        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, OwnerId, Name FROM Account WHERE Id IN :accountIds]);
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>(
            [SELECT Id, Name FROM Opportunity WHERE Id IN :oppIds]);

        List<ReferenzanfrageService.MailPayload> mails =
                new List<ReferenzanfrageService.MailPayload>();
        for (Id id : newMap.keySet()) {
            Referenzanfrage__c n = newMap.get(id);
            if (!decisionChanged(oldMap.get(id), n)) { continue; }
            // Requester = OwnerId des Datensatzes (Default bei Insert).
            // Entscheidung und Requester koennen identisch sein (Rep fragt
            // seinen eigenen Kunden an) — dann entfaellt die Mail.
            Account a = accounts.get(n.Account__c);
            if (n.OwnerId == null || (a != null && n.OwnerId == a.OwnerId)) { continue; }
            Opportunity opp = opps.get(n.Opportunity__c);
            String line = ReferenzanfrageService.noticeLine(n, a, opp);
            String subject;
            String body;
            if (n.Status__c == 'Zugesagt') {
                subject = 'Referenzanfrage Zugesagt — Kontaktdaten freigegeben';
                body = 'Deine Anfrage wurde zugesagt. Die Kontaktdaten findest du im '
                     + 'Referenz-Panel der Opportunity.\n\n• ' + line;
            } else {
                subject = 'Referenzanfrage Abgelehnt';
                body = 'Deine Anfrage wurde abgelehnt.\n\n• ' + line
                     + '\nBegruendung: ' + (String.isBlank(n.Entscheidung_Begruendung__c)
                        ? '(keine)' : n.Entscheidung_Begruendung__c);
            }
            mails.add(new ReferenzanfrageService.MailPayload(n.OwnerId, subject, body));
        }
        ReferenzanfrageService.notifyUsers(mails);
    }

    public static Boolean decisionChanged(Referenzanfrage__c o, Referenzanfrage__c n) {
        return o != null && n != null && o.Status__c == 'Offen'
            && n.Status__c != null && n.Status__c != 'Offen';
    }
}