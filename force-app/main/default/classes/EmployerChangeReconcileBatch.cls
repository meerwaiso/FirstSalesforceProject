/**
 * [SCRUM-578] Nightly Reconciliation fuer den Firmenwechsel (Design-
 * Sharing-Abschnitt): findet Qualification__c-Zeilen, deren
 * Employer_Account__c !=aktuellem Contact.AccountId ist, und zieht die
 * Share des frueheren Kontoeigentuemers ab + gibt sie dem neuen frei
 * (507-Manual-Form, SYSTEM_MODE). Ein vierter Contact-Trigger waer ein
 * Hausregel-Bruch (Contact traegt drei Legacy-Trigger, gemessen) - der
 * Reconcile-Batch ist der hauskonforme Weg.
 *
 * EHRLICHE GRENZE (wie die 575-Race-Grenze dokumentiert): Der
 * Zugriffsentzug beim Firmenwechsel ist eventual, bis zu 24 h. Wer
 * synchronen Entzug will, rulingt ein Design-Revision-Ticket
 * (Contact-Trigger), kein Tweak.
 *
 * Governor: 1 Drift-SOQL, 1 Share-SOQL, 1 Loesch-DML, 1 Insert-DML,
 * 1 Update-DML pro Chunk (200) - konstant.
 *
 * @author developer-agent
 * @date 2026-12-31
 */
global class EmployerChangeReconcileBatch implements Database.Batchable<SObject>,
                                               Database.Stateful {

    global final Integer CHUNK;

    global EmployerChangeReconcileBatch() {
        this(200);
    }

    global EmployerChangeReconcileBatch(Integer chunk) {
        this.CHUNK = chunk;
    }

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id, Contact__c, Contact__r.AccountId, Employer_Account__c '
            + 'FROM Qualification__c '
            + 'WHERE Contact__r.AccountId != null '
            + 'AND Employer_Account__c != null '
            + 'AND Employer_Account__c != Contact__r.AccountId '
            + 'WITH SYSTEM_MODE');
    }

    global void execute(Database.BatchableContext bc, List<Qualification__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        // Fruehere und aktuelle Konten je Zeile.
        Set<Id> oldAccountIds = new Set<Id>();
        Set<Id> newAccountIds = new Set<Id>();
        Map<Id, Id> newAccountByQual = new Map<Id, Id>();
        for (Qualification__c q : scope) {
            if (q.Employer_Account__c != null) {
                oldAccountIds.add(q.Employer_Account__c);
            }
            if (q.Contact__r != null && q.Contact__r.AccountId != null) {
                newAccountIds.add(q.Contact__r.AccountId);
                newAccountByQual.put(q.Id, q.Contact__r.AccountId);
            }
        }
        Set<Id> allAccounts = new Set<Id>();
        allAccounts.addAll(oldAccountIds);
        allAccounts.addAll(newAccountIds);
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        for (Account a : [
                SELECT Id, OwnerId FROM Account
                WHERE Id IN :allAccounts WITH SYSTEM_MODE]) {
            ownerByAccount.put(a.Id, a.OwnerId);
        }
        // Rollup aktualisieren (EIN DML-Schritt).
        List<Qualification__c> rollup = new List<Qualification__c>();
        for (Qualification__c q : scope) {
            Id newAcc = newAccountByQual.get(q.Id);
            if (newAcc != null && q.Employer_Account__c != newAcc) {
                rollup.add(new Qualification__c(
                    Id = q.Id, Employer_Account__c = newAcc));
            }
        }
        if (!rollup.isEmpty()) {
            Database.update(rollup, false, AccessLevel.SYSTEM_MODE);
        }
        // Shares: frueheren Owner abziehen, neuen Owner freugeben.
        List<Qualification__Share> toDelete = new List<Qualification__Share>();
        List<Qualification__Share> toInsert = new List<Qualification__Share>();
        Set<Id> qualIds = new Map<Id, Qualification__c>(scope).keySet();
        Set<Id> oldOwnerIds = new Set<Id>();
        for (Id accId : oldAccountIds) {
            Id owner = ownerByAccount.get(accId);
            if (owner != null) {
                oldOwnerIds.add(owner);
            }
        }
        // EINE Share-SOQL: bestehende Manual-Shares frueherer Owner.
        if (!oldOwnerIds.isEmpty()) {
            for (Qualification__Share s : [
                    SELECT Id, ParentId, UserOrGroupId
                    FROM Qualification__Share
                    WHERE ParentId IN :qualIds
                      AND UserOrGroupId IN :oldOwnerIds
                      AND RowCause = 'Manual'
                    WITH SYSTEM_MODE]) {
                // Nur loeschen, wenn der fruehere Owner NICHT zugleich
                // aktueller Owner ist (sonst bliebe die Share stehen).
                toDelete.add(s);
            }
        }
        Set<Id> keepUserPairs = new Set<Id>();
        for (Qualification__c q : scope) {
            Id newAcc = newAccountByQual.get(q.Id);
            if (newAcc == null) {
                continue;
            }
            Id newOwner = ownerByAccount.get(newAcc);
            if (newOwner == null) {
                continue;
            }
            // Existiert der Share schon (frueherer Owner = neuer Owner)?
            for (Qualification__Share s : toDelete) {
                if (s.ParentId == q.Id && s.UserOrGroupId == newOwner) {
                    keepUserPairs.add(s.Id);
                }
            }
            // Neue Share nur wenn nicht schon vorhanden (Idempotenz):
            // die Share-SOQL oben listet nur fruehere Owner - ein Share
            // auf den neuen Owner existiert max. durch doppelten Lauf;
            // der Duplicate-Check laeuft ueber den Insert mit allOrNone
            // = false (SHARE_EXISTS waere still verworfen).
            Qualification__Share s = new Qualification__Share();
            s.ParentId = q.Id;
            s.UserOrGroupId = newOwner;
            s.AccessLevel = 'Read';
            s.RowCause = Schema.Qualification__Share.RowCause.Manual;
            toInsert.add(s);
        }
        // Doppelte Loesch-Zeilen entfernen (Set-Sicherheit halber).
        List<Qualification__Share> deleteList = new List<Qualification__Share>();
        Set<Id> seenDelete = new Set<Id>();
        for (Qualification__Share s : toDelete) {
            if (!seenDelete.contains(s.Id) && !keepUserPairs.contains(s.Id)) {
                deleteList.add(s);
                seenDelete.add(s.Id);
            }
        }
        if (!deleteList.isEmpty()) {
            try {
                Database.delete(deleteList, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-578 Reconcile: share delete failed: '
                    + e.getMessage());
            }
        }
        if (!toInsert.isEmpty()) {
            try {
                Database.insert(toInsert, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-578 Reconcile: share insert failed: '
                    + e.getMessage());
            }
        }
    }

    global void finish(Database.BatchableContext bc) {
        // Nichts zu aggregieren (Stateful nur fuer kuenftige Meta-Daten).
    }
}
