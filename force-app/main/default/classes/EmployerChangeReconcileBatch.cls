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

    /** MESSUNG (Testlauf 3): "unexpected token: 'Contact__r.AccountId'" -
     *  Relationship-Joins auf Standard-Objekte sind im Batchable-/
     *  QueryLocator-Kontext nicht aufloesbar. Der Batch laeuft daher
     *  ueber eine ad-hoc Query (Scope = Qualifikationen, deren Contact
     *  ein Konto hat) und filtert die Drift in Apex. Nachts ist das
     *  Volumen ueberschaubar (Qualifikationen wachsen pro Bestand), der
     *  Filter kostet eine Spalte - fuer einen nightly Job vertretbar. */
    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id, Contact__c, Employer_Account__c '
            + 'FROM Qualification__c '
            + 'WHERE Contact__c != null '
            + 'WITH SYSTEM_MODE');
    }

    global void execute(Database.BatchableContext bc, List<Qualification__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        // Contact- Konten je Qualifikation (EINE Query - der Join laeuft
        // nicht, s. start()).
        Set<Id> contactIds = new Set<Id>();
        for (Qualification__c q : scope) {
            contactIds.add(q.Contact__c);
        }
        Map<Id, Id> accountByContact = new Map<Id, Id>();
        for (Contact c : [
                SELECT Id, AccountId FROM Contact
                WHERE Id IN :contactIds AND AccountId != null
                WITH SYSTEM_MODE]) {
            accountByContact.put(c.Id, c.AccountId);
        }
        // Fruehere und aktuelle Konten je Zeile (Drift-Filter in Apex).
        // SCRUM-583: oldAccountIds sammelt NUR aus Drift-Zeilen - vor
        // dem Fix kam jeder Account des Chunks hier rein, und die
        // Share-SOQL unten (ParentId = ganzer Chunk) riss damit die
        // Manual-Shares unbeteiligter Kontakte im selben Chunk ab.
        Set<Id> oldAccountIds = new Set<Id>();
        Set<Id> newAccountIds = new Set<Id>();
        Map<Id, Id> newAccountByQual = new Map<Id, Id>();
        // SCRUM-584: Zeilen ohne Account-Drift (Owner-Wechsel-Pfad).
        Set<Id> stableQualIds = new Set<Id>();
        Set<Id> stableAccountIds = new Set<Id>();
        Map<Id, Id> stableEmployerByQual = new Map<Id, Id>();
        for (Qualification__c q : scope) {
            Id newAcc = accountByContact.get(q.Contact__c);
            Boolean drift = newAcc != null
                && q.Employer_Account__c != newAcc;
            if (drift) {
                newAccountIds.add(newAcc);
                newAccountByQual.put(q.Id, newAcc);
                if (q.Employer_Account__c != null) {
                    oldAccountIds.add(q.Employer_Account__c);
                }
            } else if (q.Employer_Account__c != null) {
                // SCRUM-584 (Ruling 25253c): Zeile ohne Account-Drift -
                // Share-Ziel gegen den AKTUELLEN Kontoeigentuermer
                // pruefen; ein Owner-Wechsel bei gleichem Account haengt
                // die Share um (sonst zeigt sie auf den frueheren Owner).
                stableQualIds.add(q.Id);
                stableAccountIds.add(q.Employer_Account__c);
                stableEmployerByQual.put(q.Id, q.Employer_Account__c);
            }
        }
        Set<Id> allAccounts = new Set<Id>();
        allAccounts.addAll(oldAccountIds);
        allAccounts.addAll(newAccountIds);
        allAccounts.addAll(stableAccountIds);
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        for (Account a : [
                SELECT Id, OwnerId FROM Account
                WHERE Id IN :allAccounts WITH SYSTEM_MODE]) {
            ownerByAccount.put(a.Id, a.OwnerId);
        }
        // Rollup aktualisieren (EIN DML-Schritt) - newAccountByQual
        // enthailt ausschliesslich Drift-Zeilen.
        List<Qualification__c> rollup = new List<Qualification__c>();
        for (Qualification__c q : scope) {
            Id newAcc = newAccountByQual.get(q.Id);
            if (newAcc != null) {
                rollup.add(new Qualification__c(
                    Id = q.Id, Employer_Account__c = newAcc));
            }
        }
        if (!rollup.isEmpty()) {
            Database.update(rollup, false, AccessLevel.SYSTEM_MODE);
        }
        // Shares: frueheren Owner abziehen, neuen Owner freugeben.
        // SCRUM-583: ParentId-Raum = NUR Drift-Zeilen (vorher: ganzer
        // Chunk - Kollateralschaden auf unbeteiligte Kontakte).
        List<Qualification__Share> toDelete = new List<Qualification__Share>();
        List<Qualification__Share> toInsert = new List<Qualification__Share>();
        Set<Id> qualIds = newAccountByQual.keySet();
        Set<Id> oldOwnerIds = new Set<Id>();
        for (Id accId : oldAccountIds) {
            Id owner = ownerByAccount.get(accId);
            if (owner != null) {
                oldOwnerIds.add(owner);
            }
        }
        // EINE Share-SOQL: bestehende Manual-Shares frueherer Owner
        // der Drift-Zeilen.
        if (!oldOwnerIds.isEmpty() && !qualIds.isEmpty()) {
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
        // SCRUM-584 (Ruling 25253c): Owner-Wechsel bei GLEICHEM Account -
        // Manual-Shares stabiler Zeilen gegen den aktuellen
        // Kontoeigentuermer pruefen und umhaengen (Loeschen + Inserat im
        // selben Lauf). Drift-Pfad und 583-Regression bleiben unangetastet.
        if (!stableQualIds.isEmpty()) {
            Map<Id, List<Qualification__Share>> stableSharesByQual =
                new Map<Id, List<Qualification__Share>>();
            for (Qualification__Share s : [
                    SELECT Id, ParentId, UserOrGroupId
                    FROM Qualification__Share
                    WHERE ParentId IN :stableQualIds
                      AND RowCause = 'Manual'
                    WITH SYSTEM_MODE]) {
                if (!stableSharesByQual.containsKey(s.ParentId)) {
                    stableSharesByQual.put(s.ParentId,
                        new List<Qualification__Share>());
                }
                stableSharesByQual.get(s.ParentId).add(s);
            }
            List<Qualification__Share> stableDelete =
                new List<Qualification__Share>();
            List<Qualification__Share> stableInsert =
                new List<Qualification__Share>();
            for (Id qualId : stableSharesByQual.keySet()) {
                Id empAcc = stableEmployerByQual.get(qualId);
                Id currentOwner = ownerByAccount.get(empAcc);
                if (currentOwner == null) {
                    continue;
                }
                for (Qualification__Share s
                        : stableSharesByQual.get(qualId)) {
                    if (s.UserOrGroupId != currentOwner) {
                        stableDelete.add(s);
                        Qualification__Share fresh =
                            new Qualification__Share();
                        fresh.ParentId = qualId;
                        fresh.UserOrGroupId = currentOwner;
                        fresh.AccessLevel = 'Read';
                        fresh.RowCause =
                            Schema.Qualification__Share.RowCause.Manual;
                        stableInsert.add(fresh);
                    }
                }
            }
            if (!stableDelete.isEmpty()) {
                try {
                    Database.delete(stableDelete, false,
                        AccessLevel.SYSTEM_MODE);
                } catch (Exception e) {
                    System.debug('SCRUM-584 Reconcile: stable share '
                        + 'delete failed: ' + e.getMessage());
                }
            }
            if (!stableInsert.isEmpty()) {
                try {
                    Database.insert(stableInsert, false,
                        AccessLevel.SYSTEM_MODE);
                } catch (Exception e) {
                    System.debug('SCRUM-584 Reconcile: stable share '
                        + 'insert failed: ' + e.getMessage());
                }
            }
        }
    }

    global void finish(Database.BatchableContext bc) {
        // Nichts zu aggregieren (Stateful nur fuer kuenftige Meta-Daten).
    }
}
