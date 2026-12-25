/**
 * [SCRUM-562] RahmenvertragHandler — Trigger-Orchestrierung auf
 * Rahmenvertrag__c (Design ADR-7/8/9/10).
 *
 * before insert:  Guards (Ende > Start, Zusage > 0), Renewal-Gate wenn
 *                 Vorgaenger gesetzt (ADR-8: verfehlte Zusage →
 *                 Entscheider + Begruendung Pflicht; Identität strikt wenn
 *                 aufloesbar, Fallback sonst), Zyklus-Check der
 *                 Vaergnger-Kette, Historie der Anfangsbedingung.
 * before update:  Lock nach Ablauf (ADR-9: old.Ende < Today → jedes Update
 *                 addError), Guards erneut, Renewal-Gate bei
 *                 Ende_Datum__c-Erhoehung, Marker-Reset bei Zusage-Erhoehung
 *                 (ADR-10), Historie-Diff der Bedingungsfelder (ADR-7),
 *                 Recalc-Enqueue bei Bedingungs-Aenderung (ADR-4).
 * before delete:  abgelaufene Verträge nicht löschbar (Audit, ADR-9).
 *
 * Historie (ADR-7): getrackt werden NUR Bedingungen — Zugesagtes_Volumen_EUR__c,
 * Start_Datum__c, Ende_Datum__c (plus Stufen-Zeilen im Stufe-Handler).
 * System-Recalc-Felder werden nie getrackt; der Recalc toucht sie nur →
 * historieneutral. Wer = CreatedBy (agierender User), wann = CreatedDate.
 *
 * Bulk: pro Trigger-Kontext je eine SOQL (Vaergnger-Kette, User/Mapping),
 * Historie-Inserts gesammelt (ein DML-Satz, SYSTEM_MODE — Mechanismus-
 * Schreibpfad Haus 505/449).
 */
public without sharing class RahmenvertragHandler {

    /** before insert. */
    public static void handleBeforeInsert(List<Rahmenvertrag__c> newRecs) {
        Set<Id> vorgaengerIds = new Set<Id>();
        for (Rahmenvertrag__c v : newRecs) {
            validateTerms(v);
            if (v.Vorgaenger_Vertrag__c != null) {
                vorgaengerIds.add(v.Vorgaenger_Vertrag__c);
            }
        }
        // Eine SOQL: Vaergnger (Basis fuer Gate + Zyklus-Check).
        Map<Id, Rahmenvertrag__c> vorgaenger = new Map<Id, Rahmenvertrag__c>();
        if (!vorgaengerIds.isEmpty()) {
            List<Id> ids = new List<Id>(vorgaengerIds);
            for (Rahmenvertrag__c p : [SELECT Id, Kunde__c, Start_Datum__c, Ende_Datum__c,
                                              Zugesagtes_Volumen_EUR__c, Erreichtes_Volumen_EUR__c,
                                              Vorgaenger_Vertrag__c
                                       FROM Rahmenvertrag__c
                                       WHERE Id IN :ids]) {
                vorgaenger.put(p.Id, p);
            }
        }
        // Owner-Aufloesung fuer das Identitäts-Gate (eine SOQL).
        Set<Id> ownerIds = new Set<Id>();
        for (Rahmenvertrag__c v : newRecs) {
            if (v.OwnerId != null) { ownerIds.add(v.OwnerId); }
        }
        Map<Id, Id> ownerToManager = resolveManagers(ownerIds);

        // chainCache invalidieren, wenn diese Operation Kanten setzen/aendern
        // kann: der Cache wurde evtl. VOR den neuen Kanten geladen (Laufzeit-
        // Befund 707WU00001ce4I0: Zyklus-Check sah den frischen B->A-Edge nicht).
        for (Rahmenvertrag__c v : newRecs) {
            if (v.Vorgaenger_Vertrag__c != null) { chainCache = null; break; }
        }
        for (Rahmenvertrag__c v : newRecs) {
            if (v.Vorgaenger_Vertrag__c != null) {
                Rahmenvertrag__c p = vorgaenger.get(v.Vorgaenger_Vertrag__c);
                String gate = renewalGateMessage(v, p, ownerToManager.get(v.OwnerId));
                if (gate != null) { v.addError(gate); continue; }
                String cycle = cycleMessage(v);
                if (cycle != null) { v.addError(cycle); continue; }
            }
            // Historie der Anfangsbedingung wandert nach AFTER INSERT:
            // v.Id existiert im before-Kontext nicht (REQUIRED_FIELD_MISSING
            // auf Vertrag__c, gemessen 24.12.). Guards/Gate/Zyklus bleiben
            // hier — addError-Records erreichen after insert nie.
        }
        // Recalc-Enqueue für neu angelegte Verträge (Backfill + Level sofort).
        RahmenvertragVolumeEnqueuer.fromContractInsert(newRecs);
    }

    /** after insert: Anlage-Historie der Anfangsbedingung (Id jetzt gesetzt). */
    public static void handleAfterInsert(List<Rahmenvertrag__c> newRecs) {
        List<Rahmenvertrag_Historie__c> history = new List<Rahmenvertrag_Historie__c>();
        for (Rahmenvertrag__c v : newRecs) {
            history.add(buildHistory(v.Id, 'Zugesagtes_Volumen_EUR__c', null, fmt(v.Zugesagtes_Volumen_EUR__c)));
            history.add(buildHistory(v.Id, 'Start_Datum__c', null, fmt(v.Start_Datum__c)));
            history.add(buildHistory(v.Id, 'Ende_Datum__c', null, fmt(v.Ende_Datum__c)));
        }
        insertHistory(history);
    }

    /** before update. */
    public static void handleBeforeUpdate(List<Rahmenvertrag__c> newRecs,
                                          Map<Id, Rahmenvertrag__c> oldMap) {
        // Owner-Aufloesung VOR der Schleife (eine SOQL je Kontext, keine
        // SOQL-in-Schleife): Mapping → ManagerId (Haus 555 ADR-3).
        Set<Id> ownerIds = new Set<Id>();
        for (Rahmenvertrag__c v : newRecs) {
            if (v.OwnerId != null) { ownerIds.add(v.OwnerId); }
        }
        Map<Id, Id> ownerToManager = resolveManagers(ownerIds);

        // chainCache invalidieren bei Vaergnger-Wechsel (Kante geaendert →
        // geladener Kanten-Cache ist alt; Laufzeit-Befund 707WU00001ce4I0).
        for (Rahmenvertrag__c v : newRecs) {
            Rahmenvertrag__c o = oldMap.get(v.Id);
            if (o != null && o.Vorgaenger_Vertrag__c != v.Vorgaenger_Vertrag__c) {
                chainCache = null; break;
            }
        }
        for (Rahmenvertrag__c v : newRecs) {
            Rahmenvertrag__c old = oldMap.get(v.Id);
            // ADR-9: Lock nach Ablauf — jedes Update auf einen abgelaufenen
            // Vertrag wird abgelehnt (Recalc ueberspringt sie ohnehin).
            if (old != null && old.Ende_Datum__c != null && old.Ende_Datum__c < System.today()) {
                v.addError('SCRUM-562: This framework agreement has expired (' + fmt(old.Ende_Datum__c)
                    + ') and is locked — expired agreements cannot be changed. Create a renewal '
                    + 'agreement (successor with Vorgaenger-Vertrag) instead.');
                continue;
            }
            validateTerms(v);
            // ADR-10: Marker-Reset bei Erhoehung der Zusage (neue Basis → neu warnen).
            if (old != null && old.Zugesagtes_Volumen_EUR__c != null && v.Zugesagtes_Volumen_EUR__c != null
                && v.Zugesagtes_Volumen_EUR__c > old.Zugesagtes_Volumen_EUR__c) {
                v.Risikowarnung_Gesendet_Am__c = null;
            }
            // Renewal-Gate bei Ende-Erhoehung (ADR-8): wer laengert, muss bei
            // verfehlter Zusage entscheiden + begruenden.
            if (old != null && v.Ende_Datum__c != null && old.Ende_Datum__c != null
                && v.Ende_Datum__c > old.Ende_Datum__c) {
                Boolean missed = (v.Erreichtes_Volumen_EUR__c == null ? 0 : v.Erreichtes_Volumen_EUR__c)
                    < (v.Zugesagtes_Volumen_EUR__c == null ? 0 : v.Zugesagtes_Volumen_EUR__c);
                if (missed) {
                    String gate = renewalGateMessage(v, v, ownerToManager.get(v.OwnerId));
                    if (gate != null) { v.addError(gate); continue; }
                }
            }
        }
        // Zyklus-Check bei Vaergnger-Wechsel (in-memory, eine SOQL je Kontext).
        List<Rahmenvertrag_Historie__c> history = new List<Rahmenvertrag_Historie__c>();
        for (Rahmenvertrag__c v : newRecs) {
            if (v.Vorgaenger_Vertrag__c != null) {
                String cycle = cycleMessage(v);
                if (cycle != null) { v.addError(cycle); continue; }
            }
            Rahmenvertrag__c old = oldMap.get(v.Id);
            if (old == null) { continue; }
            // Historie-Diff NUR der Bedingungsfelder (ADR-7).
            if (old.Zugesagtes_Volumen_EUR__c != v.Zugesagtes_Volumen_EUR__c) {
                history.add(buildHistory(v.Id, 'Zugesagtes_Volumen_EUR__c',
                    fmt(old.Zugesagtes_Volumen_EUR__c), fmt(v.Zugesagtes_Volumen_EUR__c)));
            }
            if (old.Start_Datum__c != v.Start_Datum__c) {
                history.add(buildHistory(v.Id, 'Start_Datum__c', fmt(old.Start_Datum__c), fmt(v.Start_Datum__c)));
            }
            if (old.Ende_Datum__c != v.Ende_Datum__c) {
                history.add(buildHistory(v.Id, 'Ende_Datum__c', fmt(old.Ende_Datum__c), fmt(v.Ende_Datum__c)));
            }
        }
        insertHistory(history);
        // Recalc-Enqueue bei Bedingungs-Aenderung (ADR-4).
        RahmenvertragVolumeEnqueuer.fromContractUpdate(newRecs, oldMap);
    }

    /** before delete: ADR-9 Audit-Lock. */
    public static void handleBeforeDelete(List<Rahmenvertrag__c> oldRecs) {
        for (Rahmenvertrag__c v : oldRecs) {
            if (v.Ende_Datum__c != null && v.Ende_Datum__c < System.today()) {
                v.addError('SCRUM-562: Expired framework agreements cannot be deleted (audit). '
                    + 'Keep the record for history.');
            }
        }
    }

    // ---------------------------------------------------------------- Guards

    private static void validateTerms(Rahmenvertrag__c v) {
        if (v.Start_Datum__c != null && v.Ende_Datum__c != null && v.Ende_Datum__c <= v.Start_Datum__c) {
            v.addError('SCRUM-562: The end date must be after the start date.');
        }
        if (v.Zugesagtes_Volumen_EUR__c != null && v.Zugesagtes_Volumen_EUR__c <= 0) {
            v.addError('SCRUM-562: The committed annual volume must be greater than zero.');
        }
    }

    /**
     * Renewal-Gate (ADR-8): wenn die Zusage des Vaergngers (bzw. des
     * selbst-Vertraags bei Ende-Erhoehung) verfehlt wurde, sind
     * Erneuerungs_Entscheidung_Von__c + Erneuerungsbegruendung__c Pflicht.
     * Identität: der Entscheider muss der aufgeloeste Manager des Owners
     * sein — STRIKT, wenn aufloesbar (Mapping → ManagerId); andernfalls
     * (keine Manager-Daten) beliebiger Entscheider, Begruendung bleibt
     * Pflicht.
     */
    private static String renewalGateMessage(Rahmenvertrag__c v, Rahmenvertrag__c basis, Id ownerManager) {
        Decimal erreicht = (basis == null || basis.Erreichtes_Volumen_EUR__c == null)
            ? 0 : basis.Erreichtes_Volumen_EUR__c;
        Decimal zugesagt = (basis == null || basis.Zugesagtes_Volumen_EUR__c == null)
            ? 0 : basis.Zugesagtes_Volumen_EUR__c;
        if (erreicht >= zugesagt) { return null; } // Zusage erreicht/goennt → keine Pflicht
        if (v.Erneuerungs_Entscheidung_Von__c == null || v.Erneuerungsbegruendung__c == null) {
            return 'SCRUM-562 renewal gate: the predecessor agreement missed its committed volume ('
                + fmt(erreicht) + ' of ' + fmt(zugesagt) + ' EUR). Renewal requires an '
                + 'Erneuerungsentscheidung von (sales manager) and a recorded reason '
                + '(Erneuerungsbegruendung).';
        }
        if (ownerManager != null && v.Erneuerungs_Entscheidung_Von__c != ownerManager) {
            return 'SCRUM-562 renewal gate: the renewal decision must be made by the owner\'s '
                + 'resolved sales manager (Mapping/User.ManagerId), not by an arbitrary user. '
                + 'Recorded decision-maker: ' + v.Erneuerungs_Entscheidung_Von__c + '.';
        }
        return null;
    }

    /**
     * Zyklus-Check (in-memory über eine SOQL je Kontext): die Vaergnger-
     * Kette darf nicht auf sich selbst treffen. Beim INSERT ist ein Zyklus
     * konstruktionsbedingt ausgeschlossen (neue Id steht in keiner
     * bestehenden Kette); geprüft wird daher nur bei gesetztem/gewechselt
     * Vaergnger beim UPDATE.
     */
    private static Map<Id, Id> chainCache;

    private static Map<Id, Id> vorgaengerChain() {
        if (chainCache == null) {
            chainCache = new Map<Id, Id>();
            try {
                for (Rahmenvertrag__c v : [SELECT Id, Vorgaenger_Vertrag__c FROM Rahmenvertrag__c]) {
                    if (v.Vorgaenger_Vertrag__c != null) {
                        chainCache.put(v.Id, v.Vorgaenger_Vertrag__c);
                    }
                }
            } catch (QueryException e) {
                chainCache = new Map<Id, Id>();
            }
        }
        return chainCache;
    }

    private static String cycleMessage(Rahmenvertrag__c v) {
        if (v.Vorgaenger_Vertrag__c == null) { return null; }
        Map<Id, Id> chain = vorgaengerChain();
        Set<Id> seen = new Set<Id>();
        Id current = v.Vorgaenger_Vertrag__c;
        Integer guard = 0;
        while (current != null && guard < 100) {
            if (current == v.Id || !seen.add(current)) {
                return 'SCRUM-562: the predecessor chain would create a cycle (' + current
                    + ' already appears in it).';
            }
            current = chain.containsKey(current) ? chain.get(current) : null;
            guard++;
        }
        return null;
    }

    // ---------------------------------------------------------------- Aufloesung

    /**
     * Manager-Aufloesung delegiert an die gemeinsame Quelle
     * (RahmenvertragVolumeService.resolveManagerIds, Haus-Kette 555 ADR-3:
     * Mapping → ManagerId → null; Fallback = Gate bleibt mit
     * Begruendungspflicht, Identität nicht prüfbar — gemessener Datenstand
     * 24.12.2026: Mapping 2 Zeilen, 4 User mit ManagerId).
     */
    private static Map<Id, Id> resolveManagers(Set<Id> userIds) {
        return RahmenvertragVolumeService.resolveManagerIds(userIds);
    }

    // ---------------------------------------------------------------- Historie

    private static Rahmenvertrag_Historie__c buildHistory(Id contractId, String feld, String alt, String neu) {
        Rahmenvertrag_Historie__c h = new Rahmenvertrag_Historie__c(
            Vertrag__c = contractId,
            Feld__c = feld,
            Alt_Wert__c = alt,
            Neu_Wert__c = neu);
        return h;
    }

    /**
     * Historie-Inserts gesammelt, ein DML-Satz, allOrNone=TRUE: ein
     * nicht geschriebener Historieneintrag verbraucht das Audit-Argument
     * ("manchmal erhoehen wir die Zusage — spater muss sichtbar sein, was
     * galt"), deshalb darf ein Fehler den Save nicht verschlucken.
     * SYSTEM_MODE: Mechanismus-Schreibpfad Haus 505/449/509 RB-4.
     */
    private static void insertHistory(List<Rahmenvertrag_Historie__c> history) {
        if (history.isEmpty()) { return; }
        Database.insert(history, true, System.AccessLevel.SYSTEM_MODE);
    }

    private static String fmt(Decimal d) {
        return (d == null) ? null : d.toPlainString();
    }

    private static String fmt(Date d) {
        return (d == null) ? null : d.format();
    }
}
