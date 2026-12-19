# SCRUM-545 — Credit-Limit-Check vor dem Angebotsabschluss (Design)

Architect-Agent, 2026-12-19. Survey: `origin/master` @ `33de303`. Alle Shapes deploy-geprüft
(check-only validate gegen Test-Org, Job `0AfWU00000e4f5Z0AQ` — Status Succeeded, 10/10 Komponenten).
Notizen: `docs/SCRUM-545-notizen.md`.

## Ziel
Angebote mit Betrag über dem verfügbaren Kundenkredit können ohne Finance-Freigabe nicht als
`Closed Won` abgeschlossen werden; Finance pflegt Limit/Saldo auf dem Account und sieht die
überschreitenden Chance in einer Liste.

## Datenmodell (API-Namen per Describe-First festgelegt — keine Kollision, gemessen 0 Kredit-Felder)

### Account (beide Currency 18/2, wie `Open_Opportunity_Value__c`)
| Feld | API-Name | Label | trackHistory |
|---|---|---|---|
| Kreditlimit | `Credit_Limit__c` | Kreditlimit | **true** |
| Ausstehender Saldo | `Outstanding_Balance__c` | Ausstehender Saldo | **true** |

Feldhistorisierung (AC6): `Account.object-meta.xml` neu anlegen mit `<enableHistory>true</enableHistory>`
+ `trackHistory=true` auf beiden Feldern. **PO-Entscheidung zu offenem Punkt „Saldo auch
historisieren“: JA** — gleiche Sensitivität (vertrauliche Finanzdaten), kein Mehraufwand, beide Werte
in einer Related List „Field History“ für Finance nachvollziehbar.

### Opportunity
| Feld | API-Name | Typ | Rolle |
|---|---|---|---|
| Freigekennzeichen | `Credit_Approved__c` | Checkbox (default false) | nur Finance setzt/ändert (FLS) |
| Freigegebener Betrag | `Credit_Approved_Amount__c` | Currency 18/2 | **System-Snapshot** beim Freigeben (Trigger), FLS-read-only für Sales |
| Verfügbarer Kredit | `Available_Credit_Display__c` | Text-Formel (ohne `<length>`) | Anzeige AC1 |
| Kreditdifferenz | `Credit_Difference__c` | Currency-Formel 18/2 | Liste AC7 (Spalte + Filter) |

Formeln (deploy-geprüft, Cross-Object Opportunity→Account validiert):

```
Available_Credit_Display__c:
IF(ISBLANK(Account.Credit_Limit__c), "unbeschränkt",
   TEXT(Account.Credit_Limit__c - BLANKVALUE(Account.Outstanding_Balance__c, 0)))

Credit_Difference__c:
IF(ISBLANK(Account.Credit_Limit__c), 0,
   AMOUNT - (Account.Credit_Limit__c - BLANKVALUE(Account.Outstanding_Balance__c, 0)))
```

Semantik: Kunde ohne Limit → „unbeschränkt“ (Text) bzw. Differenz 0 (Nummer) → nie blockiert,
nie in der Liste (AC1, AC7).

## Gate (AC2/AC3/AC4) — Validation Rule `Credit_Limit_Gate`

```
AND(
  ISPICKVAL(StageName, "Closed Won"),
  OR(ISNEW(), ISCHANGED(StageName)),
  NOT(ISBLANK(Account.Credit_Limit__c)),
  AMOUNT > (Account.Credit_Limit__c - BLANKVALUE(Account.Outstanding_Balance__c, 0)),
  OR( NOT(Credit_Approved__c),
      ISBLANK(Credit_Approved_Amount__c),
      AMOUNT > Credit_Approved_Amount__c )
)
```
Error-Message (wörtlich AC2): „Der Betrag überschreitet den verfügbaren Kredit. Finance muss das
Angebot freigeben.“

- `OR(ISNEW(), ISCHANGED(StageName))`: Gate prüft nur den **Übergang** zu Won (und Neuanlage als
  Won) — Bestandsschutz AC8: ein bereits gewonnener Deal, der später nur edited wird, bleibt frei.
- AC4 über Snapshot: `Credit_Approved_Amount__c` = Betrag zum Freigabezeitpunkt. Erhöht der Rep den
  Betrag darüber hinaus → `AMOUNT > Snapshot` → Gate greift wieder, bis Finance neu freigibt.
  **Dokumentierte Semantik:** Senkung des Betrags unter den Snapshot entwertet die Freigabe nicht
  (Deal ist dann risikoärmer als freigegeben) — AC4 verlangt nur die Erhöhung. Test T2c pinnt das fest.
- Cross-Object-Referenz `Account.Credit_Limit__c` in der VR ist plattformseitig gültig — gemessen
  (validate grün), anders als bei SCRUM-509 (dort waren es Config-Objekte, die eine VR nicht lesen
  kann — hier keine).

## Trigger (Apex, Haus-Default statt Flow)
`OpportunityCreditApprovalTrigger` (before update + before insert) → `CreditApprovalHandler`:
- `Credit_Approved__c` wechselt auf true (oder Record wird mit true angelegt) →
  `Credit_Approved_Amount__c = Amount` (Snapshot).
- Kein SOQL, kein zweiter DML-Pfad (Feld-Update auf `trigger.new`) → keine Mixed-DML-Problematik,
  keine Governor-Limit-Risiken.
- **House 459/505:** Trigger-DML läuft im FLS-Modus des agierenden Users. Schreibender Pfad ist
  allein „Finance setzt Kennzeichen“ → Finance-PS erhält Edit auf `Credit_Approved_Amount__c`
  (siehe PS-Tabelle). Sales kann das Kennzeichen gar nicht ändern → der Trigger läuft für Sales
  nie in den Schreibpfad.

## Permission Sets (Hausregel: nie Profile; Feld-FLS ist Obergrenze, nie Boost — Muster SCRUM384)
| PS | Felder (read/edit) |
|---|---|
| `SCRUM545_Finance_Credit` | Account.Credit_Limit__c R+E, Account.Outstanding_Balance__c R+E, Opp.Credit_Approved__c R+E, Opp.Credit_Approved_Amount__c R+E (Trigger-Write-Pfad, house 459), Opp-Formelfelder R |
| `SCRUM545_Sales_Credit_Read` | Account.Credit_Limit__c R, Account.Outstanding_Balance__c R, Opp.Credit_Approved__c **R (schreibgeschützt, AC5)**, Opp.Credit_Approved_Amount__c R, Opp-Formelfelder R |

- Expliziter `fieldPermissions`-Eintrag für **jedes** neue Feld in **beiden** PS (kein Vererben).
- Objekte (Account/Opportunity CRUD) bleiben über Profile — PS trägt nur FLS (Muster SCRUM384).
- **Deploy ≠ Assign:** nach Deploy an CLI-Target-User + menschliche Test-Accounts zuweisen und
  `PermissionSetAssignment` + ein Feld-Readback durch echte Session belegen (house: 6 Ticket-Schiffe
  mit unzugewiesener PS).
- Datenklassifizierung: Formelfelder exponieren abgeleitete Kreditwerte → Read nur über die beiden
  PS (Default-FLS neuer Felder ist nicht verlässlich — messen statt annehmen, house 430).

## Finance-Liste (AC7) — **Listenansicht**, kein Report
`force-app/main/default/objects/Opportunity/listViews/Kreditueberschreitende_Chancen.listView-meta.xml`
(deploy-geprüft; Haus-Pattern: 6 bestehende Opportunity-ListViews, z. B. `Hochwertige_Chancen`):
- Spalten: `ACCOUNT.NAME` (Kunde), `CORE.USERS.ALIAS` (Verantwortlicher), `OPPORTUNITY.AMOUNT`
  (Betrag), `Available_Credit_Display__c` (verfügbarer Kredit), `Credit_Difference__c` (Differenz).
- Filter: `OPPORTUNITY.STAGE_NAME equals "Proposal/Price Quote,Negotiation/Review"`
  (**User-entschieden 2026-12-19**: späte Phase = die beiden letzten offenen Stufen; Org-Picklist
  erhoben, 10 Werte) + `Credit_Difference__c greaterThan 0`.
- `filterScope=Everything` (Finance sieht alle, nicht nur eigene).
- Begründung Report ↔ Liste: die geforderten 5 Spalten + 2 Filter sind als ListView exakt
  darstellbar, source-kontrolliert, ohne Report-Ordner/„Wer darf öffnen“-Org-Step. Report hätte
  zusätzlich Org-Konfiguration nötig — entfällt.
- Hinweis: Listenansicht-Spalte „Verantwortlicher“ nutzt ALIAS (Haus-Pattern) — Tester prüft im UI,
  ob das für Finance reicht; sonst nachzugziehen (nicht blockierend).

## Layouts
- Felder in `Account-Account Layout.layout-meta.xml` (Section „Additional Information“, Delta auf
  Master-Datei) und `Opportunity-Opportunity Layout.layout-meta.xml` (Kennzeichen + Display +
  Differenz). **Niemals org-retrieved Layout committen** (house 468/469) — Branch-Datei = Master + Delta.
- Lightning-Platzierung (Record Pages) ist Org-Step (App Builder) → nicht blockierend,
  Tester prüft beide UIs (house-Konvention).

## ADR (Kurzfassung)
1. **Kein Flow** (Haus-Default Apex bei nicht-trivialer Logik; Flows haben wiederholt
   Deploy-/Schema-Probleme verursacht). Gate = **Validation Rule** (deploy-geprüft, feldbezogene
   Fehlermeldung = „klare Meldung“ AC2, keine Governor-Limits), Snapshot = **minimaler Apex-Trigger**.
   SCRUM-509 verlagerte sein Discount-Gate zu Apex, weil eine VR keine Config-Objekte lesen kann —
   diese VR braucht keine, sie liest nur Felder (Cross-Object validiert).
2. **Snapshot-Feld statt Flag-Reset bei Betragserhöhung:** Ein Trigger, der `Credit_Approved__c`
   beim Erhöhen des Betrags zurücksetzt, würde im Edit-Kontext des Reps laufen — Rep hat kein Edit-
   FLS auf das Kennzeichen → house 459: FLS-Exception, Rep könnte Amount gar nicht mehr ändern.
   Snapshot-Vergleich in der VR löst AC4 ohne jeden Schreibpfad in Rep-Kontext.
3. **Beide Account-Felder historisiert** (PO-Empfehlung Saldo: angenommen, s. o.).
4. **ListView statt Report** (Begründung s. o.).
5. **Bestandsschutz über `OR(ISNEW(), ISCHANGED(StageName))`** — VR blockiert nur den Won-Übergang.

## Sharing / Org
Keine Änderung an OWD, Sharing Rules, Role Hierarchy (PO bestätigt; Felder allein über FLS).
Keine Org-Setup-Schritte außer der optionalen Lightning-Platzierung (nicht blockierend).

## Governor Limits / Betrieb
Trigger: ein Durchlauf, kein SOQL, Feld-Update auf trigger.new. VR: deklarativ. Liste: deklarativ.
Neue VR auf Standard-Object Opportunity: bestehende Testklassen sind nicht betroffen, solange sie
keine Kreditlimits setzen (Feld neu, Default leer → Gate-Bedingung false) — CI-Drift-Gate verifiziert
das ohnehin (house 442: nach RESULT STATE zählen, falls doch).

## Test-Plan (technische ACs für Developer/Tester)
- **T1 FLS** (AC5, Haus 430/470 — falsifizierbare Asserts gegen Describe-Flags, nie try/catch-SELECTs):
  User ohne PS → `isAccessible()==false` auf allen 5 neuen Feldern; Sales-PS → `isAccessible() &&
  !isUpdateable()` (auch Credit_Approved__c); Finance-PS → `isUpdateable()` auf den 4 Edit-Feldern.
  Muster: `SCRUM359NewsletterConsentFlsTest` / SCRUM-509-FlsTest. Testklassen mit `runAs`
  (fls-gate.py im CI).
- **T2 VR-Gate** (AC2/AC3/AC4): (a) Limit 100k/Saldo 60k, Amount 50k, kein Freigabe-Flag →
  `Closed Won` wirft Exception mit exakter Meldung; (b) Amount 30k → passiert; (c) Freigegeben bei
  100k, danach Amount 120k → blockiert; Amount 90k (Senkung) → passiert (dokumentierte Semantik);
  (d) kein Limit, Amount 1 Mio → passiert.
- **T3 Snapshot-Trigger:** Finance setzt Flag bei Amount 100k → `Credit_Approved_Amount__c == 100k`;
  Re-Freigabe nach Erhöhung aktualisiert den Snapshot.
- **T4 Bestandsschutz** (AC8): Deal bereits Won (Limit überschritten), späteres Edit ohne
  Stage-Wechsel → keine Exception.
- **T5 Display-Formel:** ohne Limit → „unbeschränkt“; mit Limit 100k/Saldo 60k → „40000“ (bzw.
  Formatierung — Tester pinnt den exakten TEXT-Wert).
- **T6 Feldhistorie** (AC6): **nicht** als Apex-Assert (FieldHistoryArchive INVALID_TYPE, house
  544/449) → Verifikation: CLI-Messung `FieldDefinition.IsFieldHistoryTracked` via Tooling +
  Tester prüft Field-History-Related-List im UI (Wer/Wann/Alt/Neu nach einem Limit-Wechsel).
- **T7 Liste** (AC7): Tester UI/E2E — Zeilen = genau die offenen späten Deals mit Überschreitung,
  alle 5 Spalten gefüllt.
- Testklassen in den Repo-Stand nehmen (unresolved test classes färben Drift Gate rot, house 483);
  Deploy in Test-Org mit `--test-level RunSpecifiedTests --tests SCRUM545*` (nie RunLocalTests).
  Gate-Skripte: `scripts/apex-gate.sh --base origin/master --tests SCRUM545*`,
  `scripts/fls-check.sh` für jedes neue Feld.

## Offene Punkte (blockieren die Implementierung NICHT)
- [ ] Lightning-Record-Page-Platzierung der neuen Felder (App Builder) → @devops-agent /
  @tester-agent prüft beide UIs.
- [ ] PS-Zuweisung an konkrete Finance-/Sales-Personen (Wer gehören wozu) → org-Step bei
  Assignment-Zeitpunkt; Test-Org: CLI-User + Test-Accounts.
- [ ] Feld-History-Retention ist Org-Setting (Default) — falls Finance länger als Default
  nachweisen muss, separater Org-Step → @po-agent klären mit Finance.
