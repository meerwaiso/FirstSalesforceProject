/**
 * [SCRUM-562] SCRUM562RahmenvertragGuardTest — Lock nach Ablauf (ADR-9),
 * Renewal-Gate beide Zweige (ADR-8: verfehlt → Entscheider+Bgruendung
 * Pflicht, Identität strikt wenn aufloesbar; erfuellt → keine Pflicht),
 * Zyklus-Check der Vaergnger-Kette.
 *
 * House-Pattern SCRUM509DiscountApprovalTest: User+PSA nur in @testSetup,
 * Business-DML in runAs(PS-User).
 */
@isTest
private class SCRUM562RahmenvertragGuardTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        // mgr zuerst: rep.Ref hat ManagerId auf mgr (Haus-Kette 555 ADR-3).
        List<User> users = new List<User>();
        User mgr = new User(ProfileId = p.Id, LastName = 'SCRUM562GuardMgr', Alias = 's562gmg',
            Email = 'scr562_gmgr@scr562.example.invalid', Username = 'scr562_gmgr@scr562.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin');
        users.add(mgr);
        insert users;
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562GuardRep', Alias = 's562gpr',
            Email = 'scr562_grep@scr562.example.invalid', Username = 'scr562_grep@scr562.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', ManagerId = mgr.Id);
        insert rep;
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet
                                 WHERE Name LIKE 'SCRUM562%']) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        psa.add(new PermissionSetAssignment(AssigneeId = rep.Id,
            PermissionSetId = psIds.get('SCRUM562_Rahmenvertraege_Sales')));
        insert psa;
    }

    private static User fixtureUser(String role) {
        String uname = (role == 'mgr') ? 'scr562_gmgr@scr562.example.invalid'
                                       : 'scr562_grep@scr562.example.invalid';
        return [SELECT Id FROM User WHERE Username = :uname LIMIT 1];
    }

    /** Laufender Vertrag (Zusage 200k) + Won-Deals bis erreichtes Volumen. */
    private static Id mkContractWithVolume(Id kunde, Decimal zugesagt, Decimal erreicht) {
        Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = kunde,
            Start_Datum__c = Date.today().addDays(-30),
            Ende_Datum__c = Date.today().addDays(335),
            Zugesagtes_Volumen_EUR__c = zugesagt);
        insert v;
        if (erreicht > 0) {
            insert new Opportunity(Name = 'V562 guard-deal', AccountId = kunde,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = erreicht);
        }
        return v.Id;
    }

    // ---------- ADR-9: abgelaufener Vertrag ist gelockt ----------
    @isTest
    static void expiredContractLockedAgainstUpdateAndDelete() {
        User rep = fixtureUser('rep');
        Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Locked');
            insert a;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today().addDays(-400),
                Ende_Datum__c = Date.today().addDays(-1),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
        }
        DmlException upd = null; DmlException del = null;
        System.runAs(rep) {
            try {
                update new Rahmenvertrag__c(Id = contractId, Zugesagtes_Volumen_EUR__c = 150000);
            } catch (DmlException e) { upd = e; }
            try {
                delete [SELECT Id FROM Rahmenvertrag__c WHERE Id = :contractId];
            } catch (DmlException e) { del = e; }
        }
        System.assert(upd != null, 'ADR-9: an expired agreement cannot be changed.');
        System.assert(upd != null && upd.getMessage().contains('expired'),
            'ADR-9: message names the lock, got: ' + (upd == null ? 'null' : upd.getMessage()));
        System.assert(del != null, 'ADR-9: an expired agreement cannot be deleted (audit).');
    }

    // ---------- ADR-8: verfehlte Zusage → Nachfolge nur mit Entscheidung ----------
    @isTest
    static void renewalGateMissedPredecessorRequiresDecision() {
        User rep = fixtureUser('rep');
        User mgr = fixtureUser('mgr');
        Id accountId = null; Id predId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Renewal');
            insert a;
            accountId = a.Id;
            predId = mkContractWithVolume(accountId, 200000, 90000); // 90k von 200k
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c p = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :predId];
            System.assertEquals(90000, p.Erreichtes_Volumen_EUR__c,
                'precondition: predecessor missed its commitment (90k of 200k).');
        }
        // Ohne Entscheidung abgelehnt
        DmlException noDecision = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag__c(Kunde__c = accountId, Vorgaenger_Vertrag__c = predId,
                    Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                    Zugesagtes_Volumen_EUR__c = 200000);
            } catch (DmlException e) { noDecision = e; }
        }
        System.assert(noDecision != null, 'ADR-8: renewal without a decision is refused.');
        System.assert(noDecision != null && noDecision.getMessage().contains('renewal gate'),
            'ADR-8: message names the gate, got: '
            + (noDecision == null ? 'null' : noDecision.getMessage()));
        // Falscher Entscheider (rep ist nicht sein Manager) abgelehnt —
        // Identität STRIKT, weil ManagerId aufgelöst ist (gemessener
        // Datenstand 24.12.2026: User.ManagerId gepflegt).
        DmlException wrongDecider = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag__c(Kunde__c = accountId, Vorgaenger_Vertrag__c = predId,
                    Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                    Zugesagtes_Volumen_EUR__c = 200000,
                    Erneuerungs_Entscheidung_Von__c = rep.Id,
                    Erneuerungsbegruendung__c = 'Ich entscheide das schon');
            } catch (DmlException e) { wrongDecider = e; }
        }
        System.assert(wrongDecider != null,
            'ADR-8: a decision by a non-manager is refused while the manager resolves.');
        // Richtiger Entscheider (Manager) + Begruendung → geht
        System.runAs(rep) {
            insert new Rahmenvertrag__c(Kunde__c = accountId, Vorgaenger_Vertrag__c = predId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                Zugesagtes_Volumen_EUR__c = 200000,
                Erneuerungs_Entscheidung_Von__c = mgr.Id,
                Erneuerungsbegruendung__c = 'Kunde hat Marktanteil ausgebaut, Zusage bleibt realistisch');
        }
        System.runAs(rep) {
            System.assertEquals(1, [SELECT COUNT() FROM Rahmenvertrag__c
                                    WHERE Vorgaenger_Vertrag__c = :predId],
                'ADR-8: the gated renewal succeeds with manager decision + reason.');
        }
    }

    // ---------- ADR-8: erfüllte Zusage → keine Pflichtfelder ----------
    @isTest
    static void renewalGateMetCommitmentNeedsNoDecision() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id predId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Renewal Met');
            insert a;
            accountId = a.Id;
            predId = mkContractWithVolume(accountId, 100000, 150000); // 150k von 100k
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            insert new Rahmenvertrag__c(Kunde__c = accountId, Vorgaenger_Vertrag__c = predId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                Zugesagtes_Volumen_EUR__c = 120000);
        }
        System.runAs(rep) {
            System.assertEquals(1, [SELECT COUNT() FROM Rahmenvertrag__c
                                    WHERE Vorgaenger_Vertrag__c = :predId],
                'ADR-8: met commitment — renewal without decision fields.');
        }
    }

    // ---------- ADR-8: Ende-Erhöhung bei verfehlter Zusage gateet ----------
    @isTest
    static void renewalGateOnEndeIncrease() {
        User rep = fixtureUser('rep');
        User mgr = fixtureUser('mgr');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Extend');
            insert a;
            accountId = a.Id;
            contractId = mkContractWithVolume(accountId, 200000, 90000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        // Ende-Erhöhung ohne Entscheidung → abgelehnt
        DmlException blocked = null;
        System.runAs(rep) {
            try {
                update new Rahmenvertrag__c(Id = contractId,
                                            Ende_Datum__c = Date.today().addDays(400));
            } catch (DmlException e) { blocked = e; }
        }
        System.assert(blocked != null, 'ADR-8: extending an under-committed agreement is gated.');
        // Mit Manager-Entscheidung + Begründung → geht
        System.runAs(rep) {
            update new Rahmenvertrag__c(Id = contractId,
                                        Ende_Datum__c = Date.today().addDays(400),
                                        Erneuerungs_Entscheidung_Von__c = mgr.Id,
                                        Erneuerungsbegruendung__c = 'Strategischerkunde, Q1-Starthandel');
        }
    }

    // ---------- Zyklus-Check ----------
    @isTest
    static void predecessorCycleRejected() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id aId = null; Id bId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Cycle');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c a1 = new Rahmenvertrag__c(Kunde__c = accountId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert a1;
            aId = a1.Id;
            // Damit der Renewal-Gate beim Insert von B (Vorgaenger A) nicht
            // dazwischenfunct: A's Zusage per Won-Deal erreichen.
            insert new Opportunity(Name = 'V562 cycle-deal', AccountId = accountId,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 100000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c b = new Rahmenvertrag__c(Kunde__c = accountId,
                Vorgaenger_Vertrag__c = aId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert b;
            bId = b.Id;
        }
        // A.Vorgaenger = B, obwohl B.Vorgaenger = A → Zyklus
        DmlException cycle = null;
        System.runAs(rep) {
            try {
                update new Rahmenvertrag__c(Id = aId, Vorgaenger_Vertrag__c = bId);
            } catch (DmlException e) { cycle = e; }
        }
        System.assert(cycle != null, 'Cycle: A→B→A predecessor chain is rejected.');
        System.assert(cycle != null && cycle.getMessage().contains('cycle'),
            'Cycle: message names the cycle, got: '
            + (cycle == null ? 'null' : cycle.getMessage()));
    }

    // ---------- Realismus: Rep legt gueltigen Vertrag an (runAs-Pfad) ----------
    @isTest
    static void repWithSalesPsCanCreateValidContract() {
        User rep = fixtureUser('rep');
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 RepPath');
            insert a;
            insert new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(365),
                Zugesagtes_Volumen_EUR__c = 250000);
            System.assertEquals(1, [SELECT COUNT() FROM Rahmenvertrag__c],
                'A rep holding the Sales PS creates the agreement end-to-end.');
        }
    }
}
