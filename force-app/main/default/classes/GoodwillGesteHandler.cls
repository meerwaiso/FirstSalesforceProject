/**
 * [SCRUM-561] GoodwillGesteHandler — die gesamte Logik der Gutmachungs-Geste.
 *
 * Design: docs/SCRUM-561-design.md (Architect-Agent, 24.12.2026). Der Trigger
 * ist duenne Delegation (House-Shape FollowupObligationTrigger), hier liegt:
 *
 * before insert:
 *   a) Account__c aus dem Case fuellen (EINE bulkifizierte Query).
 *   b) Initialstatus (ADR-3, Schwellen STRIKT): Wert_Euro__c > 100 ODER
 *      12-Monats-Summe des Accounts > 500 -> 'Freigabe ausstehend',
 *      sonst 'Zugesagt' (AC2: ohne zusaetzliche Freigabe gilt sie sofort).
 *   c) 12-Monats-Summe: EINE Aggregate-Query, CreatedDate = LAST_N_DAYS:365,
 *      zaehlt nur Status Zugesagt/Erledigt (PO-Annahme A1; ausstehend ist
 *      noch kein Versprechen, abgelehnt zaehlt nicht).
 *      ORG-QUECK: CreatedDate = LAST_N_MONTHS:N liefert in der Test-Org
 *      0 Zeilen (gemessen 24.12.2026: LAST_N_MONTHS:1/2/12 -> 0,
 *      LAST_N_DAYS:30/TODAY -> alle Records) — daher 365 Tage statt
 *      Monaten; fuers Threshold-Logik-aquivalent.
 *
 * before update (Guard, ADR-4/ADR-5):
 *   a) Freigabe-Entscheidung (Status -> Zugesagt/Abgelehnt) nur fuer
 *      Teamleiter-PS-Inhaber (Discriminator = Permission Set, PSA-Query im
 *      House-Shape DemoDevicWriteoffGuard). Bei Abgelehnt muss
 *      Ablehnungsgrund__c gefuellt sein (Guard, nicht ValRule — eine ValRule
 *      kann keine PSA-Mitgliedschaft lesen). Freigeber/Freigabedatum werden
 *      auch bei Ablehnung gesetzt (wer hat entschieden).
 *   b) Erledigt-Markierung nur Owner oder Teamleiter, nur aus Zugesagt;
 *      Erledigungsdatum__c = Date.today() (Trigger-Write, System-PS).
 *   c) Fremde Gesten unveranderlich (PO-Annahme A2): jede andere Feld-
 *      änderung an einer fremden Geste -> addError. Eigene Intake-Felder
 *      nur vom Owner und nur solange Status in {Freigabe ausstehend,
 *      Zugesagt}; nach Erledigt/Abgelehnt gesperrt. Teamleiter darf
 *      Intake-Felder fremder Gesten NICHT ändern (nur Freigabe-Felder).
 *   d) Wert-Integritaet: Owner ändert Wert_Euro__c bei Status Zugesagt und
 *      gilt jetzt Wert > 100 ODER Account-Summe > 500 -> Status zurück auf
 *      'Freigabe ausstehend', Freigeber/Freigabedatum geräumt. Schließt die
 *      Lücke "erst 100 € anlegen, dann auf 500 € ändern".
 *
 * after insert: keine Rollups (ADR-6: Account-Übersicht = Related List +
 * Report).
 *
 * Trigger-Writes laufen im FLS-Kontext des savedenden Users (House
 * 442/445/505): Account__c, Freigeber__c, Freigabedatum__c,
 * Erledigungsdatum__c brauchen editable-FLS -> SCRUM561_Goodwill_System.
 *
 * @author developer-agent
 * @date 2026-12-24
 */
public with sharing class GoodwillGesteHandler {

    public static final String STATUS_AUSSTEHEND = 'Freigabe ausstehend';
    public static final String STATUS_ZUGESAGT = 'Zugesagt';
    public static final String STATUS_ABGELEHNT = 'Abgelehnt';
    public static final String STATUS_ERLEDIGT = 'Erledigt';

    /** ADR-3: Schwellen STRIKT (> 100 bzw. > 500; Genau-Grenze = keine Freigabe Pflicht). */
    public static final Decimal WERT_SCHWELLE = 100;
    public static final Decimal SUMME_SCHWELLE = 500;

    private static final String TEAMLEITER_PS = 'SCRUM561_Goodwill_Teamleiter';

    // ------------------------------------------------------------------
    // before insert
    // ------------------------------------------------------------------
    public static void handleBeforeInsert(List<Goodwill_Geste__c> newRecords) {
        if (newRecords.isEmpty()) {
            return;
        }
        // a) Account__c aus dem Case fuellen — EINE Query.
        Set<Id> caseIds = new Set<Id>();
        for (Goodwill_Geste__c g : newRecords) {
            if (g.Case__c != null) {
                caseIds.add(g.Case__c);
            }
        }
        Map<Id, Id> caseToAccount = new Map<Id, Id>();
        if (!caseIds.isEmpty()) {
            for (Case c : [SELECT Id, AccountId FROM Case WHERE Id IN :caseIds]) {
                caseToAccount.put(c.Id, c.AccountId);
            }
        }
        for (Goodwill_Geste__c g : newRecords) {
            if (g.Account__c == null && g.Case__c != null) {
                g.Account__c = caseToAccount.get(g.Case__c);
            }
        }

        // b)+c) Initialstatus aus Wert und 12-Monats-Summe — EINE Aggregate-Query.
        Set<Id> accIds = new Set<Id>();
        for (Goodwill_Geste__c g : newRecords) {
            if (g.Account__c != null) {
                accIds.add(g.Account__c);
            }
        }
        Map<Id, Decimal> sums = new Map<Id, Decimal>();
        if (!accIds.isEmpty()) {
            for (AggregateResult ar : [
                    SELECT Account__c, SUM(Wert_Euro__c) s
                    FROM Goodwill_Geste__c
                    WHERE Account__c IN :accIds
                      AND CreatedDate = LAST_N_DAYS:365
                      AND Status__c IN ('Zugesagt', 'Erledigt')
                    GROUP BY Account__c]) {
                sums.put((Id) ar.get('Account__c'), (Decimal) ar.get('s'));
            }
        }
        for (Goodwill_Geste__c g : newRecords) {
            Decimal summe = sums.containsKey(g.Account__c) ? sums.get(g.Account__c) : 0;
            Boolean brauchtFreigabe = istWertUeberSchwelle(g.Wert_Euro__c)
                    || istSummeUeberSchwelle(summe);
            g.Status__c = brauchtFreigabe ? STATUS_AUSSTEHEND : STATUS_ZUGESAGT;
        }
    }

    // ------------------------------------------------------------------
    // before update — Guard
    // ------------------------------------------------------------------
    public static void handleBeforeUpdate(List<Goodwill_Geste__c> newRecords,
                                          Map<Id, Goodwill_Geste__c> oldMap) {
        if (newRecords.isEmpty()) {
            return;
        }
        Id runningUser = UserInfo.getUserId();

        // Teamleiter-Discriminator: EINE PSA-Query, lazy (nur wenn noetig).
        Boolean isTeamleiter = null;

        // Erledigungsdatum- und Freigabe-Schwellen-Pruefung braucht die
        // Account-Summe — Aggregate nur starten, wenn ein Wert change vorkommt.
        Set<Id> accIdsForReval = new Set<Id>();
        for (Goodwill_Geste__c g : newRecords) {
            Goodwill_Geste__c old = oldMap.get(g.Id);
            if (old != null && g.Wert_Euro__c != old.Wert_Euro__c && g.Account__c != null) {
                accIdsForReval.add(g.Account__c);
            }
        }
        Map<Id, Decimal> sums = new Map<Id, Decimal>();
        if (!accIdsForReval.isEmpty()) {
            for (AggregateResult ar : [
                    SELECT Account__c, SUM(Wert_Euro__c) s
                    FROM Goodwill_Geste__c
                    WHERE Account__c IN :accIdsForReval
                      AND CreatedDate = LAST_N_DAYS:365
                      AND Status__c IN ('Zugesagt', 'Erledigt')
                    GROUP BY Account__c]) {
                sums.put((Id) ar.get('Account__c'), (Decimal) ar.get('s'));
            }
        }

        for (Goodwill_Geste__c g : newRecords) {
            Goodwill_Geste__c old = oldMap.get(g.Id);
            if (old == null) {
                continue;
            }
            Boolean isOwner = g.OwnerId == runningUser;
            Boolean statusChanged = g.Status__c != old.Status__c;
            Boolean intakeChanged = istIntakeGeaendert(g, old);

            // ---- c0) Fremde Geste: JEDE Feldanderung pruefen --------------
            // Review-Befund Architect 25025: der bisherige Guard c verglich nur
            // die 5 Intake-Felder — ein Nicht-Owner mit System-PS konnte
            // Freigeber__c, Freigabedatum__c, Erledigungsdatum__c und Account__c
            // direkt ueberschreiben. Jetzt: Vergleich ALLER Felder (laeuft VOR
            // den Trigger-Writes der Branches a/b/d — die vergleichen nie mit
            // old). Nicht-Owner + kein Teamleiter: keine Aenderung an fremder
            // Geste. Teamleiter (fremd): nur Freigabe-Felder Status__c/
            // Ablehnungsgrund__c.
            if (!isOwner) {
                List<String> fremdChanged = geaenderteFelder(g, old);
                if (!fremdChanged.isEmpty()) {
                    if (isTeamleiter == null) {
                        isTeamleiter = istTeamleiterInhaber(runningUser);
                    }
                    if (!isTeamleiter) {
                        g.addError('Fremde Gesten duerfen von Nicht-Teamleitung nicht geaendert werden (Feld: '
                                + fremdChanged.get(0) + ').');
                        continue;
                    }
                    List<String> unerlaubt = new List<String>();
                    for (String f : fremdChanged) {
                        if (f != 'Status__c' && f != 'Ablehnungsgrund__c') {
                            unerlaubt.add(f);
                        }
                    }
                    if (!unerlaubt.isEmpty()) {
                        g.addError('Die Teamleitung darf an fremden Gesten nur Status und Ablehnungsgrund aendern (Feld: '
                                + unerlaubt.get(0) + ').');
                        continue;
                    }
                }
            }

            // ---- a) Freigabe-Entscheidung --------------------------------
            if (statusChanged
                    && (g.Status__c == STATUS_ZUGESAGT || g.Status__c == STATUS_ABGELEHNT)) {
                if (isTeamleiter == null) {
                    isTeamleiter = istTeamleiterInhaber(runningUser);
                }
                if (!isTeamleiter) {
                    g.addError('Nur die Teamleitung kann Gesten freigeben oder ablehnen.');
                    continue;
                }
                if (g.Status__c == STATUS_ABGELEHNT
                        && blank(g.Ablehnungsgrund__c) && blank(old.Ablehnungsgrund__c)) {
                    g.addError('Bei einer Ablehnung muss ein Ablehnungsgrund angegeben werden.');
                    continue;
                }
                g.Freigeber__c = runningUser;
                g.Freigabedatum__c = DateTime.now();
            }

            // ---- b) Erledigt-Markierung -----------------------------------
            if (statusChanged && g.Status__c == STATUS_ERLEDIGT) {
                if (isTeamleiter == null) {
                    isTeamleiter = istTeamleiterInhaber(runningUser);
                }
                if (!isOwner && !isTeamleiter) {
                    g.addError('Nur der Owner oder die Teamleitung kann eine Geste als erledigt markieren.');
                    continue;
                }
                if (old.Status__c != STATUS_ZUGESAGT) {
                    g.addError('Eine Geste kann nur aus dem Status Zugesagt als erledigt markiert werden.');
                    continue;
                }
                g.Erledigungsdatum__c = Date.today();
            }

            // ---- c) Fremde Gesten unveraenderlich (PO-Annahme A2) ----------
            if (intakeChanged) {
                if (!isOwner) {
                    // Weder Owner noch Teamleiter duerfen Intake-Felder ändern;
                    // auch der Teamleiter nur Freigabe-Felder (Design c+e).
                    g.addError('Intake-Felder (Typ, Wert, Grund, Zusagedatum, Case) duerfen nur vom Owner der Geste geaendert werden.');
                    continue;
                }
                if (old.Status__c == STATUS_ERLEDIGT || old.Status__c == STATUS_ABGELEHNT) {
                    g.addError('Nach Erledigt oder Abgelehnt kann die Geste nicht mehr geaendert werden.');
                    continue;
                }
            }

            // ---- d) Wert-Integritaet ---------------------------------------
            if (isOwner && g.Wert_Euro__c != old.Wert_Euro__c
                    && old.Status__c == STATUS_ZUGESAGT) {
                Decimal summe = sums.containsKey(g.Account__c) ? sums.get(g.Account__c) : 0;
                if (istWertUeberSchwelle(g.Wert_Euro__c) || istSummeUeberSchwelle(summe)) {
                    g.Status__c = STATUS_AUSSTEHEND;
                    g.Freigeber__c = null;
                    g.Freigabedatum__c = null;
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // after insert — keine Rollups (ADR-6)
    // ------------------------------------------------------------------

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------
    private static Boolean istWertUeberSchwelle(Decimal wert) {
        return wert != null && wert > WERT_SCHWELLE;
    }

    private static Boolean istSummeUeberSchwelle(Decimal summe) {
        return summe != null && summe > SUMME_SCHWELLE;
    }

    private static Boolean blank(String s) {
        return s == null || s.trim() == '';
    }

    private static Boolean istIntakeGeaendert(Goodwill_Geste__c g, Goodwill_Geste__c old) {
        return g.Geste_Typ__c != old.Geste_Typ__c
                || g.Wert_Euro__c != old.Wert_Euro__c
                || g.Grund__c != old.Grund__c
                || g.Zusagedatum__c != old.Zusagedatum__c
                || g.Case__c != old.Case__c;
    }

    /**
     * Alle vergleichbaren Felder zwischen new und old — fuer Guard c0
     * (fremde Geste unveraenderlich, Review-Befund 25025). Bewusst VOLLSTAENDIG:
     * auch die vom Trigger geschriebenen Felder (Freigeber, Freigabedatum,
     * Erledigungsdatum, Account) — ein USER darf sie an einer fremden Geste
     * nicht direkt setzen; der Trigger schreibt sie selbst (nach c0).
     * OwnerId zaehlt mit (Transfer nur ueber separaten Mechanismus).
     */
    private static List<String> geaenderteFelder(Goodwill_Geste__c g, Goodwill_Geste__c old) {
        List<String> changed = new List<String>();
        if (g.Geste_Typ__c != old.Geste_Typ__c) changed.add('Geste_Typ__c');
        if (g.Wert_Euro__c != old.Wert_Euro__c) changed.add('Wert_Euro__c');
        if (g.Grund__c != old.Grund__c) changed.add('Grund__c');
        if (g.Zusagedatum__c != old.Zusagedatum__c) changed.add('Zusagedatum__c');
        if (g.Case__c != old.Case__c) changed.add('Case__c');
        if (g.Account__c != old.Account__c) changed.add('Account__c');
        if (g.Status__c != old.Status__c) changed.add('Status__c');
        if (g.Ablehnungsgrund__c != old.Ablehnungsgrund__c) changed.add('Ablehnungsgrund__c');
        if (g.Freigeber__c != old.Freigeber__c) changed.add('Freigeber__c');
        if (g.Freigabedatum__c != old.Freigabedatum__c) changed.add('Freigabedatum__c');
        if (g.Erledigungsdatum__c != old.Erledigungsdatum__c) changed.add('Erledigungsdatum__c');
        if (g.OwnerId != old.OwnerId) changed.add('OwnerId');
        return changed;
    }

    /**
     * Teamleiter-Discriminator (ADR-4): Membership in der Permission Set
     * SCRUM561_Goodwill_Teamleiter. PSA-Query im House-Shape
     * DemoDevicWriteoffGuard (SCRUM-468): Marker-PS zuerst, dann
     * PermissionSetAssignment fuer den laufenden User.
     */
    private static Boolean istTeamleiterInhaber(Id runningUser) {
        List<PermissionSet> marker = [
                SELECT Id FROM PermissionSet WHERE Name = :TEAMLEITER_PS LIMIT 1];
        if (marker.isEmpty()) {
            return false;
        }
        List<PermissionSetAssignment> mine = [
                SELECT Id FROM PermissionSetAssignment
                WHERE PermissionSetId = :marker[0].Id AND AssigneeId = :runningUser];
        return !mine.isEmpty();
    }
}