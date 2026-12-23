# SCRUM-550 — Design: Vorverkaufte Servicestunden (Blöcke, Zeitbuchungen, Überzug, Monatsreport)

**Revision 1** (2026-12-22). Autor: architect-agent.
Branch: `feature/SCRUM-550-servicestunden-kontingente` (Basis `d05ca20` = origin/master).
Dieses Dokument ist die verbindliche Build-Spec. Jira-Kommentare sind Zustellung; bei
Namensabweichung gilt **HIER**. Vorab-Lektüre Pflicht: `docs/SCRUM-521-design.md` und
`docs/SCRUM-538-design.md` (Konzern-Hierarchie `ParentId`, SYSTEM_MODE-Hausregel,
Queueable-Kette) sowie `docs/SCRUM-550-notizen.md` (Org-Fakten, User-Entscheidungen 22.12.).

## Ziel

Servicestunden werden je Kunde in Blöcken (`Stundenblock__c`) vorverkauft; Arbeiten auf Cases
wird als `Zeitbuchung__c` erfasst und automatisch vom am frühesten ablaufenden Block verbraucht
(mehrblockingfähig, 1.5-Faktor an Wochenenden/Feiertagen, Konzern-Elternblöcke bei Erlaubnis);
nicht gedeckte Zeit wird als `Überzug` (Verbrauchszeile ohne Block) erfasst und von der
Teamleitung entschieden; ein monatlicher Abschluss je Kunde sperrt den Monat und snapshottet
die Report-Zahlen.

## User-Entscheidungen (22.12.2026, via PO/Clarify — verbindlich)

| # | Frage | Entscheidung |
|---|---|---|
| U1 | AC3 „außerhalb Regel-Arbeitszeiten“ | Nur **Datum**: Buchung an Samstag/Sonntag oder Feiertag → Faktor 1.5; Feiertagsliste als Config-Objekt. Keine Uhrzeit. |
| U2 | AC9 Schwellen | Rest ≤ **20 %** der Anfangs-Stunden ODER Ablauf in ≤ **30** Tagen — konfigurierbar (`Kontingent_Config__c`); je Block + Schwelle max. eine Benachrichtigung. |
| U3 | AC11 Migration | Nur **Mechanismus** (CSV-Spec + Verifikations-Query); echte Excel-Datei folgt später vom User. |
| U4 | AC5 „Priorität dringend“ | = Case.Priority **High** (Bestands-Picklist High/Medium/Low; kein neuer Wert — Org-Describe 22.12.). |

## ADR-1: Apex, kein Flow

Rekursion über die `ParentId`-Ahnenkette (AC4), Event-Sourcing-Replay über alle Buchungen
(AC6), Bulk-Verarbeitung, Nightly-Scheduling, Queueable-Ketten: **Flows rekurrieren nicht und
haben keine Chaining-Semantik.** Haus-Default Apex bei nicht-trivialer Logik; Repo enthält
bereits keine Flows. apiVersion **67.0** (`sfdx-project.json`).
**API-67-Folge (Hausregel SCRUM-521 Rev 2, hier verbindlich):** alle Schreibpfade des
Kontingent-Engine laufen explizit im Systemkontext — DML `Database.update/delete(records, false,
AccessLevel.SYSTEM_MODE)` (Enum-Member ist `SYSTEM_MODE`, nicht `SYSTEM`), SOQL mit
`WITH SYSTEM_MODE`-Klausel (hinter der WHERE-Clause). Begründung: ab API 67 laufen
Database-Operationen standardmäßig im User Mode des ausführenden Users; der Engine muss
service-verwaltete Felder (`Rest_Stunden__c` etc.) auch für User ohne Edit-FLS schreiben können.
Effekt: **keine `_Write`-Permission-Sets nötig** — alle Service-Felder sind in allen PS
`editable=false`.

## ADR-2: Datenmodell

Alle API-Namen sind Spec — nie aus Jira-Kommentaren kopieren (Markup korruptiert `__c`).
Number-Felder: Stunden = `precision 18, scale 2` (Haus: Opportunity.Amount 18,2); Faktor `3,2`.

### 2.1 `Stundenblock__c` (Vorkontingent je Kunde)
| Feld | Typ | Pflege |
|---|---|---|
| `Account__c` | Lookup(Account), required | User (Innendienst) |
| `Anfangs_Stunden__c` | Number(18,2), required | User; nach Insert **niemand** (Guard: before-update addError bei Änderung) |
| `Rest_Stunden__c` | Number(18,2), default 0 | **nur Engine** (SYSTEM_MODE); Init = Anfangs_Stunden bei Insert (Trigger) |
| `Ablaufdatum__c` | Date, required | User |
| `Konzern_Erlaubnis__c` | Checkbox, default false | User (Innendienst) — Eltern-Block darf von Nachkommen verbraucht werden |
| `Aus_Altdaten_Import__c` | Checkbox, default false | Migration (AC11) — unterdrückt Benachrichtigungen |
| `Notify_Low_Stock__c` | Date | **nur Notify-Job** (einmal je Schwelle) |
| `Notify_Ablauf__c` | Date | **nur Notify-Job** |
| `Block_Status__c` | **Formel** Text: `IF(Ablaufdatum__c < TODAY(), "Abgelaufen", IF(Rest_Stunden__c <= 0, "Erschöpft", "Aktiv"))` | automatisch |
| `Days_To_Expiry__c` | **Formel** Number: `Ablaufdatum__c - TODAY()` | automatisch |

Sharing: OWD **Private**; `OwnerId` = `Account.OwnerId` (Trigger bei Insert + Owner-Wechsel —
Account Owner hat R auf seinen Block, AC9-Empfänger ist ohnehin der Owner). Innendienst:
`View All` + `Modify All` per PS (Zeilenzugriff ohne Share-Maschinerie). Agent: Read-Share auf
die Blöcke **seines gebuchten Kunden** + erlaubte Eltern-Blöcke — Vergabe beim Anlegen der
Zeitbuchung (§ 4.4, Duplicate-Guard).

### 2.2 `Zeitbuchung__c` (gearbeitete Zeit auf einem Case)
| Feld | Typ | Pflege |
|---|---|---|
| `Case__c` | Lookup(Case), required | Agent |
| `Account__c` | Lookup(Account) | Trigger/Engine füllt aus Case (Bulk, ein Query) |
| `Buchungsdatum__c` | Date, required („Tag“) | Agent |
| `Dauer_Stunden__c` | Number(18,2), required > 0 | Agent |
| `Taetigkeit__c` | Text(255) | Agent |
| `Faktor__c` | Number(3,2), default 1.00 | **nur Engine** (U1: Wochenende/Feiertag → 1.50) |
| `Wirksame_Stunden__c` | **Formel** Number(18,2): `Dauer_Stunden__c * Faktor__c` | automatisch |
| `Storniert__c` | Checkbox, default false | Korrektur-Flow (Engine/TL); stornierte Buchungen nimmt das Replay raus |
| `Korrektur_von__c` | Self-Lookup | Korrektur-Flow |
| `Korrektur_Grund__c` | Text(255) | Pflicht wenn `Korrektur_von__c` gesetzt (Validierungsregel) |

Regeln: **physisches Löschen gesperrt** — before-delete-Trigger `addError` („Löschung nur über
Korrektur (Storno + Neubuchung)“), Ausnahme `Test.isRunningTest()` (Test-Cleanup).
Korrektur (AC6/AC7): Storno der Originalbuchung (`Storniert__c=true`) + **neue** Buchung mit
`Buchungsdatum__c` = laufender Monat (AC7: „Korrekturen buchen in den laufenden Monat“) und
`Korrektur_von__c`-Referenz. Das Voll-Replay der Engine (ADR-3) stellt den Saldo wieder her.
**Interpretation (im Review zu bestätigen):** „als wäre die Buchung von Anfang an korrekt
gewesen“ = Vollsaldo-Korrektur über alle Blöcke durch das Replay, KEIN Replay am
Original-Stichtag. Delta-Fall: Originalbuchung lag auf einem inzwischen abgelaufenen Block —
dann verbraucht die Korrektur den heute frühestablaufenden Block. Für die seltene
Original-Stichtag-Semantik wäre ein `Korrigiert_Fuer_Tag__c`-Feld nötig — **nicht** gebaut
(offene Punkte § 10).

### 2.3 `Stundenverbrauch__c` (Verbrauchszeile: Buchung → Block, oder Überzug)
Master-Detail zu `Zeitbuchung__c` (required) — Sharing erbt vom Parent; FLS-Gate hat
Master-Detail ausgenommen (Commit 2dbba7f).
| Feld | Typ | Pflege |
|---|---|---|
| `Stundenblock__c` | Lookup(Stundenblock__c), **null bei Überzug-Zeilen** | Engine |
| `Reihenfolge__c` | Number(3,0) | Engine (Verbrauchsreihenfolge 1..n) |
| `Zugebuchte_Stunden__c` | Number(18,2) | Engine |
| `Ist_Ueberzug__c` | Checkbox, default false | Engine |
| `Ueberzug_Entscheidung__c` | Picklist: `Offen` (default) / `Abgerechnet` / `Vom_Block_abgezogen` / `Erlasst` | Teamleitung |
| `Entscheid_Kommentar__c` | Text(255) | Teamleitung („warum“) |

Wer/wann der Entscheidung: Standard `LastModifiedById`/`LastModifiedDate` (SYSTEM_MODE-Schreibpfad
des Teams setzt sie nicht — TL-Entscheidung ist User-DML, Audit entsteht naturally).
Überzug-Zeile = nicht gedeckte `Wirksame_Stunden` einer Buchung (AC5: „deutlich als Überzug
sichtbar“). Entscheidungen:
- `Abgerechnet` = nur Status + Report-Spalte; **keine** Rechnungsartefakte in Salesforce
  (Sales Cloud only, keine Billing-Integration im Scope) — Finance rechnet außerhalb ab.
- `Vom_Block_abgezogen` = Engine verrechnet die Überzug-Stunden vom nächsten aktiven Block
  (frühester Ablauf zuerst, `Rest > 0`); **Validierung:** Entscheidung nur wählbar wenn ein
  solcher Block existiert, sonst addError mit Hinweis. Bei späterem Blockzugang: keine
  Nachholung — Entscheidung war nur mit vorhandenem Block zulässig.
- `Erlasst` = Stunden verfallen ohne Verbrauch; Zeile bleibt für Audit erhalten.
Decisions-Verarbeitung: bei Update der Entscheidung → Queueable → `recalcAccount` (Replay
wendet Entscheidungen deterministisch in `LastModifiedDate`-Reihenfolge an).
Before-delete-Guard wie 2.2 (Test-Ausnahme).

### 2.4 `Feiertag__c` (U1-Config)
`Datum__c` Date required, `Bezeichnung__c` Text(120). OWD **Public Read Only**; Pflege
(Innendienst) per PS C/R/E. Kein Bundesland-Modell — Liste wird gepflegt (User ist in
Niedersachsen; generisch genug für alle).

### 2.5 `Kontingent_Config__c` (U2-Config, Single-Record)
`Fast_Leer_Prozent__c` Number(3,0) default 20, `Ablauf_Warn_Tage__c` Number(3,0) default 30.
Single-Record-Konvention Haus (SCRUM-516/521: before-insert-Trigger blockiert zweiten Record
per addError). OWD Public Read Only; Edit nur Innendienst/Teamleitung per PS.
**Kein Custom Metadata** (FLS nicht pro Profil vergbar — SCRUM-521 ADR-2).

### 2.6 `Monatsabschluss__c` (Sperre + Snapshot je Kunde/Monat)
| Feld | Typ | Pflege |
|---|---|---|
| `Account__c` | Lookup(Account), required | Teamleitung/Innendienst (Close-Vorgang) |
| `Monat__c` | Date, required — **immer Erster des Monats**; Trigger normalisiert | User |
| `Gekaufte_Stunden__c` | Number(18,2) | **nur Engine beim Close** |
| `Verbrauchte_Stunden__c` | Number(18,2) | nur Engine beim Close |
| `Verfallene_Stunden__c` | Number(18,2) | nur Engine beim Close |
| `Ueberzug_Stunden__c` | Number(18,2) | nur Engine beim Close |
| `Rest_Stunden__c` | Number(18,2) | nur Engine beim Close |

Snapshot-Semantik (gerechnet im Close-Moment):
- **Gekauft** = Summe `Anfangs_Stunden__c` der Blöcke mit `CreatedDate` im Monat **ohne**
  `Aus_Altdaten_Import__c` (Migrationsblöcke sind keine Neukäufe des Monats).
- **Verbraucht** = Summe `Zugebuchte_Stunden__c` aller Nicht-Überzug-Zeilen, deren Buchung
  (`Storniert=false`) im Monat bucht.
- **Verfallen** = Summe `Rest_Stunden__c` der Blöcke, deren `Ablaufdatum__c` in den Monat fällt.
- **Überzug** = Summe `Zugebuchte_Stunden__c` (bzw. effective Dauer) der Überzug-Zeilen mit
  Buchung im Monat.
- **Rest** = `Kontingent_Reststunden__c` des Accounts am Close-Tag.
Guards: (a) before-insert: ein Close je Account+Monat (Query-Sibling-Guard, addError bei
Duplikat — Single-Record-Konvention pro Account); (b) **Sperre (AC7):** before-insert/update/
undelete auf `Zeitbuchung__c`: existiert für `Account__c` + Monat von `Buchungsdatum__c` ein
`Monatsabschluss` → addError („Monat abgeschlossen — Korrekturen buchen in den laufenden
Monat“). Ausnahme: `Test.isRunningTest()` nicht nötig (Guard ist verhaltenstestbar mit Fixtures).
Nachträgliches Update des Closings: nur Techniker-Route (keine Business-Änderung; Snapshot
wird nie recomputed).

### 2.7 Bestandsfelder (Account, Case)
- Account: `Kontingent_Reststunden__c` Number(18,2) — **nur Engine**: Summe `Rest_Stunden__c`
  aller nicht abgelaufener Blöcke; `Kontingent_Naechstes_Ablauf__c` Date — **nur Engine**:
  frühestes `Ablaufdatum__c` aller Blöcke mit `Rest > 0`, nicht abgelaufen. (AC8 „auf einen
  Blick“.)
- Case: `Kontingent_Reststunden__c` Number(18,2) und `Kontingent_Naechstes_Ablauf__c` Date —
  **Cross-Object-Formeln** auf die Account-Felder (ein Level, zulässig). Stets aktuell ohne
  Trigger; FLS-Einträge readable in allen drei PS.
- Layouts: Account- und Case-Layout-Items (Classic, Repo `.layout-meta.xml` = **master + Delta
  dieses Tickets, niemals Org-Retrieve** — Memory 468/469; Lightning-Platzierung = Org-Step § 9).

## ADR-3: Recalc-Engine = Voll-Replay (Event Sourcing), Queueable-Kette

Warum kein inkrementelles DML: AC6 verlangt, dass eine verspätete Korrektur den Saldo **inkl.
älterer Blöcke** wiederherstellt — nur ein Replay aller gültigen Buchungen in (Buchungsdatum,
CreatedDate)-Reihenfolge ist dazu korrektfähig. Haus-Präzedenz: `GroupRollupService`,
`ForecastRecalcService`, `CommissionStatementRecalcBatch`.

`KontingentService.recalcAccount(Id accountId)` (Kern, aufrufbar aus Trigger/Queueable/Batch):
1. Blöcke des Accounts + erlaubte Ahnen-Blöcke (`WITH SYSTEM_MODE`, Order by Ablaufdatum aufsteigend —
   AC2 „frühest ablaufend zuerst“; Ahnenkette über `ParentId`, Haus-Traversal aus 521, Zyklus-Guard).
2. Gültige Buchungen (`Storniert=false`, `Account__c` = Kunde, Order by Buchungsdatum, CreatedDate).
3. Replay je Buchung: Faktor nach U1 (Wochenende/Feiertag-Liste `Feiertag__c`, ein Query vor der
   Schleife — **kein SOQL in der Schleife**); Verteilung der `Wirksame_Stunden`: eigene Blöcke
   zuerst, dann Eltern-Blöcke mit `Konzern_Erlaubnis__c=true` (AC4 „eigene Stunden der Tochter
   gehen immer vor“); je Block nur bis `Ablaufdatum >= Buchungsdatum` und bis `Rest` erschöpft;
   Überzug-Zeile(n) für Rest (AC5).
4. Entscheidungen `Vom_Block_abgezogen` in `LastModifiedDate`-Reihenfolge anwenden (§ 2.3).
5. DML: Block-`Rest_Stunden__c`, Verbrauch-Zeilen (Delta-Insert/Update/Delete nur der
   Ableitung — Original-Zeilen mit Entscheidung bleiben erhalten: Ableitung macht
   Engine-Zeilen am `Korrektur_Grund`/`Reihenfolge` fest… **Vereinfachung, die der Developer
   umzusetzen hat:** Überzug-Entscheidungszellen werden nie gelöscht; Block-Verbrauchszeilen
   der Replay-Erzeugung werden pro Buchung per Delete+Insert ersetzt, Zeilen mit
   `Ueberzug_Entscheidung__c != Offen` bleiben und werden in Schritt 4 respektiert),
   Account-Summenfelder — alles `SYSTEM_MODE`, **DML-Chunks 50** (SCRUM-521-Notizen).
6. `recalcMany(Set<Id>)`: Dedupe, ein Queueable pro Trigger-Lauf (`KontingentRecalcJob`,
   Kette wie `GroupRollupEnqueuer/Job`).

Trigger: `ZeitbuchungTrigger` (after insert/update: Account-Ids dedupen → Queueable;
before insert: `Account__c` aus Case bulk-fillen; before delete: Guard § 2.2),
`StundenverbrauchTrigger` (after update: Änderung der Entscheidung → Queueable recalc),
`StundenblockTrigger` (after insert: `Rest=Anfangs`, `OwnerId=Account.OwnerId`; after update:
Owner-Änderung → Re-Share § 4.4; before insert/update: Anfangs-Stunden-Guard + Monats-Close-Sperre
ist bei Buchung — Block-Änderungen (Ablaufdatum!) lösen `recalcAccount` aus),
`MonatsabschlussTrigger` (after insert: Snapshot via Queueable; before insert: Duplikat-Guard).

## ADR-4: Konzern (AC4) über bestehende `ParentId`-Hierarchie

Kein eigenes Zuordnungsobjekt — der live gegangene Strang (521/538) hängt an `ParentId`;
Paralleles würde Zahlen dual pflegen. consumption-Ordnung je Buchung: **eigene Blöcke des
Kunden** (Ablauf aufsteigend) → **Ahnen-Blöcke mit `Konzern_Erlaubnis__c=true`** (ab nächstem
Vorfahren aufwärts, je Ebene Ablauf aufsteigend). „Eigene Stunden der Tochter gehen immer vor“
= eigene Blöcke werden vor jedem Eltern-Block verbraucht — auch wenn ein Eltern-Block später
abläuft. Erlaubnis-Flag sitzt auf dem **Eltern-Block** (Innendienst setzt ihn); wirkt für den
gesamten Teilbaum (alle Nachkommen, beliebige Tiefe — Rekursion wie 521).

## ADR-5: Überzug & „dringend“ (AC5)

- Ungedeckte Zeit **immer** Überzug (Uniformity: auch bei nicht-dringenden Cases —
  Geschäftsziel „niemand arbeitet unbezahlt, niemand verbraucht Stunden ohne Anspruch“).
  „Dringend wird nie gestoppt“ ist **kein** Blockier-Mechanismus, sondern die Aussage, dass
  die Buchung ohne Kontingent zulässig bleibt und als Überzug erfasst wird.
- Mapping U4: „dringend“ = `Priority = High`. Die Priorität selbst **beeinflusst die
  Verbrauchlogik nicht** (sie ist im Überzug-Kontext die fachliche Warnung: Teamleitung sieht
  High-Priority-Überzug zuerst — Report-Sortierung, kein Feld-Design).
- Sichtbarkeit „deutlich“: Überzug-Zeile (Liste auf dem Case über Relation),
  `Monatsabschluss.Ueberzug_Stunden__c`, Report-Spalte (§ 7).

**Revision 2026-12-23 (SCRUM-551, Architect-Kommentar 24947):** Surface (1) „Liste
auf dem Case über Relation" ist 2-Hop (Case ← Zeitbuchung.Case__c ← Stundenverbrauch
via MD) — eine Related List lässt sich aus dem Schema nicht direkt bauen.
Umsetzung als echtes Spiegel-Feld: `Stundenverbrauch__c.Case__c` (Lookup zu Case,
House-Pattern-Name statt Fall__c, `relationshipName` `Stundenverbraeuche`,
required=false). Engine setzt es bei jeder erzeugten Zeile (Normal + Überzug);
das Voll-Replay synchronisiert den Mirror auf ALLEN Zeilen — auch auf erhaltenen
Entscheidungs-Zeilen (nur der Spiegel; Entscheidungs-Felder bleiben unangetastet),
ein Booking-Case-Wechsel heilt damit beim nächsten Recalc automatisch.
FLS: readable=true, editable=false in SCRUM550_Agent + SCRUM550_Teamleitung
(Innendienst keinen Eintrag — ADR-8, kein Objektezugriff auf Stundenverbrauch).
Related List „Stundenverbraeuche" im Case-Layout (Spalten Ist_Ueberzug,
Zugebuchte_Stunden, Ueberzug_Entscheidung; zeigt alle Verbrauchszeilen des Cases,
nicht filterbar — Überzug-Zeilen über die Ist_Ueberzug-Spalte erkennbar,
architect-accepted). Backfill Test-Org einmalig per Recalc; in Prod existieren
zum Release keine Verbrauchszeilen (Feature erstausend, Migration importiert nur
Blöcke) — bei Release per COUNT-Verifikation belegen, nicht per Skript.

## ADR-6: Benachrichtigung (AC9) + Migration (AC11)

`KontingentNotifyJob` (Batch, chunked 50) + `KontingentNotifyScheduler` **täglich 04:00**
(`System.schedule`, Cron `0 0 4 * * ?` — Developer prüft Kollision mit `GroupRollupNightly`
03:00 und anderen Schedulers vor dem Anlegen; Memory: `CronTrigger`/`ScheduledJob` in
Test-Org nicht querybar → Beleg = `System.schedule` akzeptiert + `AsyncApexJob` nach erstem
Lauf). Empfänger: `Account.OwnerId`. Kanal: **Inline-`Messaging.SingleEmailMessage`**
(Haus-Präzedenz `CampaignOverBudgetNotifier`/`OpportunityOverdueNotification`; kein
EmailTemplate-Verzeichnis im Repo).
Kandidaten je Block (nur `Block_Status != Abgelaufen`… genau: nicht abgelaufen ODER
Ablauf-in-Zukunft; `Aus_Altdaten_Import__c=true` ⇒ **niemals** benachrichtigt, AC11):
- **Fast leer:** `Rest > 0` AND `Rest ≤ Fast_Leer_Prozent__c/100 * Anfangs_Stunden` AND
  `Notify_Low_Stock__c = null` → Mail + Setzen von `Notify_Low_Stock__c = Today()` (einmalig).
- **Ablauf bald:** `Rest > 0` AND `Days_To_Expiry ≤ Ablauf_Warn_Tage__c` AND
  `Notify_Ablauf__c = null` → Mail + Setzen von `Notify_Ablauf__c = Today()` (einmalig).
Beide Schwellen je Block entkoppelt (max. 2 Mails lifetime je Block — U2).

**Migration (U3):** Mechanismus = CSV-Spec + Import-Pfad + Verifikation, keine Business-Logik:
- CSV-Spalten: `Account_External_Id|Anfangs_Stunden|Rest_Stunden|Ablaufdatum` (Account-Import
  nutzt External-Id-Match, Haus-Data-Loader-Konvention; Developer dokumentiert den Weg im
  PR — Data Loader oder `sf data upsert` bei < 10k Zeilen).
- Import setzt `Aus_Altdaten_Import__c=true` (Benachrichtigungs-Sperpe, AC11).
- Verifikations-Query im PR/Handoff: Anzahl importierter Blöcke + Summen
  (Anfangs/Rest) gegen Excel-Stichtag — **Zählregel: ein Kriterium, das 0 Records matcht,
  ist ungeprüft** (AC11-Zahlen kommen mit der echten Datei vom User; bis dahin ist
  AC11 = „Mechanismus vorhanden + Test-Import mit Fixtures grün“, was der Developer mit
  Fixture-CSV in `SCRUM550MigrationTest` beweist).

## ADR-7: Sharing-Modell (PO: „Mechanismus designt der Architect“)

| Objekt | OWD | Zeilenzugriff |
|---|---|---|
| `Stundenblock__c` | Private | Owner = Account-Owner (Trigger); Innendienst `View All`+`Modify All` (PS); Agent Read-Share (§ 4.4); Teamleitung: kein PO-Anspruch (sieht Überzug-Kontext über Buchungen) |
| `Zeitbuchung__c` | Private | Owner = Erfasser (Agent); Agent E auf eigene (Owner); Teamleitung `View All`+`Modify All` (PS, „C/R/E auf alle“); Delete-Guard § 2.2 |
| `Stundenverbrauch__c` | (MD zu Buchung) | erbt Buchung-Sharing; TL-Entscheidungs-Edit: `Modify All` auf Stundenverbrauch (PS) |
| `Monatsabschluss__c` | Private | Owner = Closer; Teamleitung + Innendienst `View All` (PS) |
| `Feiertag__c`, `Kontingent_Config__c` | Public Read Only | Pflege per PS (Innendienst; Config auch TL) |

Rollen-Hierarchie: Test-Org hat **keine zugewiesenen Rollen** (SCRUM-467-Befund, 22.12.
bestätigt: PSA zeigt nur PS-basierte Zuordnungen) — Teamleitung-Abdeckung läuft über
`View All`/`Modify All` der PS, **nicht** über Hierarchie. Prod-Release: Rollen-Check als
Org-Step (§ 9) — falls Prod Rollen nutzt, ist `View All` harmlos (superset).

AC12 (Negativtest): User **ohne** SCRUM550-PS sieht keine fremden Blöcke/Salden — OWD Private
+ keine FLS-Einträge ⇒ `sf data query`/UI leer. Testartefakt des Testers (`runAs` mit
Standard-User ohne PS; Negativ-Probe **falsifizierbar** gestalten: `System.assert(false)`
inside try verbieten — Memory 430/470: Assert auf `getDescribe().isAccessible()=false` bzw.
leere Query-Ergebnisse unter runAs).

## ADR-8: Permission-Set-Design (nie Profil; House `SCRUM550_*`)

Drei PS, **explizite `fieldPermissions` je Feld** (keine Vererbung — Hausregel; required
Felder sind von fls-gate/Plattform ausgenommen, aber hier explizit trotzdem):

1. `SCRUM550_Agent` — objectPermissions: `Zeitbuchung__c` C/R/E (kein Delete — Guard),
   `Stundenverbrauch__c` R, `Stundenblock__c` R, `Monatsabschluss__c` R.
   fieldPermissions (readable=true, editable=false): `Account.Kontingent_Reststunden__c`,
   `Account.Kontingent_Naechstes_Ablauf__c`, `Case.Kontingent_Reststunden__c`,
   `Case.Kontingent_Naechstes_Ablauf__c`, alle `Stundenblock__c`-Felder,
   `Stundenverbrauch__c.Ist_Ueberzug__c/Zugebuchte_Stunden__c/Reihenfolge__c/
   Ueberzug_Entscheidung__c/Entscheid_Kommentar__c` (read-only).
   editable=true: eigene Buchungs-Felder (`Case__c, Account__c, Buchungsdatum__c,
   Dauer_Stunden__c, Taetigkeit__c, Korrektur_Grund__c` — Korrektur_von/Storniert/Faktor/
   Wirksame: **false**, Engine-Space).
2. `SCRUM550_Teamleitung` — objectPermissions: `Zeitbuchung__c` View All+Modify All,
   `Stundenverbrauch__c` View All+Modify All, `Monatsabschluss__c` C/R + View All,
   `Kontingent_Config__c` R. fieldPermissions: alle neuen Felder readable;
   editable=true nur `Ueberzug_Entscheidung__c`, `Entscheid_Kommentar__c` (+ Close-Relevantes
   auf Monatsabschluss vor dem Snapshot: `Account__c, Monat__c`).
3. `SCRUM550_Innendienst` — objectPermissions: `Stundenblock__c` View All+Modify All (+C/R/E),
   `Feiertag__c` C/R/E, `Kontingent_Config__c` C/R/E, `Monatsabschluss__c` R+View All.
   fieldPermissions: alle `Stundenblock__c`-Felder editable (außer Engine-Space
   `Rest_Stunden__c/Notify_*` — false), `Feiertag__c`/`Kontingent_Config__c` Felder editable.
**Alle Service-Felder** (`Rest_Stunden__c`, `Faktor__c`, `Notify_*`, Snapshot-Felder,
Account-Summen, `OwnerId`-Mechanik) in **allen** PS `editable=false` — Engine läuft
SYSTEM_MODE (ADR-1), damit ist die 505-Falle (User-Mode-Trigger-DML) ausgeschlossen.
**Zuweisung ist Pflicht-Handoff-Delta** (Memory: sechs Tickets mit unzugewiesener PS):
Developer weist die PS in Test-Org zu (CLI-User `devops-agent@cline.test` + menschliches
Testkonto) und readet ein Feld durch eine echte Session zurück — Zuweisungs-Liste aus
`PermissionSetAssignment` + ein Feld-Readback stehen im Developer-Handoff-Kommentar.

## ADR-9: Governor-Limits & Bulk

- Kein SOQL in Schleifen (Feiertags-Liste, Blöcke, Buchungen: je ein Query vor dem Replay).
- DML-Chunks 50; Queueable-Kette statt ein Batch über alle Accounts (Haus 521).
- Trigger dedupen Account-Ids (Set) → ein Queueable pro Kontext.
- Notify-Job: Batch 50, je Block max. 2 Mails lifetime; E-Mail-Versand-Limits bei > 10k
  Block-Kandidaten unbeachtlich (Realität: Hunderte Blöcke) — `Messaging.SingleEmailMessage`
  pro Mail im Chunk, ` limits`-Watch im Test.
- Formeln (`Wirksame_Stunden`, `Block_Status`, Case-Cross-Objekt) kosten keine Logic-Limits.

## 7: Monatsreport (AC10) — Source-Artefakt

Report-Typ auf `Stundenverbrauch__c` (Detail mit Buchungs-/Block-Spalten) + Report
`reports/Sales/SCRUM550_Monatsreport_Servicestunden.report-meta.xml` (Haus-Präzedenz
SCRUM-537 `SCRUM537_Kampagnen_ROI_Ranking` + 521 `Schluesselkunden_Gruppen` inkl. eigenem
Report-Typ). Gruppierung: Account → Monat (Buchungsdatum), Spalten: Gekauft/Verbraucht/
Verfallen/Überzug/Rest je Monat + Summenzeile. **Exaktheit (AC10):** Snapshot
(`Monatsabschluss`) vs. Report-Summen — Tester verifiziert mit Fixtures (Buchungen über
mehrere Blöcke, Überzug, Korrektur, Migration). Report-Tab-Zugriff = Org-Step (§ 9).
Zusätzlich: `Monatsabschluss__c`-Liste auf Account (Related List) als „Monatsreport je Kunde“
im UI.

## 8: Test-Design (PR-Gate, nicht Bonus — Skill architect-design-workflow)

- `SCRUM550KontingentEngineTest`: AC1 (Buchung zieht ab), AC2 (Mehrfachblock, frühester
  Ablauf zuerst), AC3/U1 (Faktor 1.5 Sa/So/Feiertag — Fixture-Feiertage), AC4 (Tochter
  consume Eltern-Block erst nach eigenen; Erlaubnis aus), AC5 (Überzug ohne Kontingent,
  High-Case wird nie blockiert, drei Entscheidungen inkl. Validierung „Abziehen ohne Block“),
  AC6 (späte Korrektur: Storno+Neubuchung → Saldo inkl. älterer Blöcke; Audit-Felder),
  AC7 (Close-Sperre addError; Korrektur in laufendem Monat; Snapshot unverändert).
- `SCRUM550NotifyTest`: AC9 (Schwellen aus Config, Einmaligkeit je Schwelle+Block,
  Import-Block nie, Empfänger = Owner) — E-Mail-Abfang über `Limits`/Test-Double oder
  `Messaging.SingleEmailMessage`-Queue-Prüfung (Haus: `CampaignOverBudgetNotifyTest`).
- `SCRUM550FlsTest`: AC12 Negativ — runAs User ohne PS: `isAccessible()=false` auf
  Block-/Buchungs-Feldern, leere Queries; Positiv: je Rolle die CRUD/FLS-Matrix aus § 5.
  **fls-gate.py-Konformität:** Testklassen, die neue Felder anfassen, benennen PS oder
  nutzen runAs (Memory 517).
- `SCRUM550MigrationTest`: AC11-Mechanismus mit Fixture-CSV (Import-Flag, Summen-Verifikation,
  keine Notifications).
- E2E (Tester, `tests/e2e/SCRUM-550-*.spec.ts`): AC8 (Account/Case-Feldanzeige), Buchungs-
  Erfassung über UI, Überzug-Sichtbarkeit, Monatsabschluss-Close — Locator **proben**,
  frontdoor.jsp-Session (Tester-Skill), kein `networkidle` auf Lightning.
- Deckung: jede AC1–AC12-Zeile hat einen benannten Test (Tabelle im Developer-Handoff).

## 9: Org-Setup-Schritte (kein Source; Readback pflicht)

| # | Schritt | Org | Readback |
|---|---|---|---|
| S1 | OWD **Private** für `Stundenblock__c`, `Zeitbuchung__c`, `Stundenverbrauch__c`, `Monatsabschluss__c` (Feiertag/Config: Public Read Only) | Test-Org (Deploy-Zeit) + Prod (Release) | Setup-Seite (OWD nicht SDR-retrievable, Haus 424) + Negativ-Query als Beleg |
| S2 | PS-Zuweisung: SCRUM550_Agent/Teamleitung/Innendienst an Test-User (devops-agent@cline.test + Testkonto) | Test-Org | `PermissionSetAssignment`-Liste + Feld-Readback (Developer-Handoff) |
| S3 | PS-Zuweisung Prod (anwenderseitig nach Release) | Prod-Org | wie S2 (DevOps/PO) |
| S4 | Report-Tab `SCRUM550_Monatsreport` für Teamleitung/Innendienst sichtbar | Test+Prod | Report im UI öffnen |
| S5 | Lightning-Komponenten-Platzierung (Account/Case-Record-Pages, Related Lists) — Repo trackt nur Classic | Test+Prod | UI-Sicht (Tester E2E) |
| S6 | Scheduler 04:00 anlegen/aktivieren | Test-Org | `System.schedule` akzeptiert + `AsyncApexJob` |
| S7 | Echte Excel-Datei → Import (U3, folgt vom User) | Prod (Release-Zeit) | Zähl-Verifikation § 6 |

## 10: Offene Punkte (blockieren die Implementierung NICHT)

- [ ] AC6-Interpretation (Korrektur bucht am laufenden Tag, Vollsaldo via Replay; § 2.2) —
  PO/user bestätigen; falls Original-Stichtag-Semantik gewünscht: `Korrigiert_Fuer_Tag__c`
  als Folge-Ticket.
- [ ] „Abgerechnet“ = nur Status, keine Rechnungs-Integration (§ 2.3) — PO bestätigen.
- [ ] Echte Migrations-Datei (U3) — User liefert sie zum Release; bis dahin Fixture-Test.
- [ ] S4/S5 Org-Steps — DevOps (Release) bzw. Tester-Verifikation.
- [ ] Scheduler-Zeit-Kollision 04:00 — Developer prüft bestehende Schedulers vor dem Anlegen.

## Akzeptanzkriterien → Artefakt-Mapping (für Review/Test)

| AC | Artefakt | Test |
|---|---|---|
| AC1 Buchung zieht vom Block ab | `KontingentService`, `ZeitbuchungTrigger` | EngineTest |
| AC2 frühester Ablauf zuerst, Mehrfachblock | Replay-Ordering § 3/ADR-4 | EngineTest |
| AC3 1.5-Faktor | `Faktor__c` + `Feiertag__c` (U1) | EngineTest |
| AC4 Konzern-Elternblock | `ParentId`-Traversal + `Konzern_Erlaubnis__c` | EngineTest |
| AC5 dringend nie gestoppt, Überzug sichtbar, 3 Entscheidungen | `Ist_Ueberzug__c`+`Ueberzug_Entscheidung__c`, Guards | EngineTest + E2E |
| AC6 Korrektur stellt Saldo her, Audit | Storno/Replay, `Korrektur_*`-Felder | EngineTest |
| AC7 Monat unveränderlich | `MonatsabschlussTrigger`-Sperre | EngineTest |
| AC8 Reststunden+Ablauf auf Account/Case | Account-/Case-Felder + Layouts | E2E |
| AC9 Benachrichtigung einmalig | `KontingentNotifyJob` + `Notify_*`-Felder | NotifyTest |
| AC10 Monatsreport exakt | Report-Typ+Report + Snapshot | Report-Verifikation (Tester) |
| AC11 Migration ohne Notifications | `Aus_Altdaten_Import__c` + CSV-Spec | MigrationTest |
| AC12 Negativ-Zugriff | OWD Private + PS-Matrix | FlsTest (runAs, falsifizierbar) |
