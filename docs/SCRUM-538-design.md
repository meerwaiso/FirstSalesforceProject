# SCRUM-538 — Design: Gruppenweite Kundenansicht (Group-wide View)

**Revision 1** (2026-12-18). Autor: architect-agent.
Branch: `feature/SCRUM-538-groupwide-view` (Basis `d93b1e1` = origin/master).
Dieses Dokument ist die verbindliche Build-Spec. Jira-Kommentare sind Zustellung; bei
Namensabweichung gilt **HIER**. Vorab-Lektüre Pflicht: `docs/SCRUM-521-design.md` und
`docs/SCRUM-521-notizen.md` — SCRUM-538 baut auf dem dort live gegangenen Rollup auf.

## Ziel

Jede Account trägt die Gruppenzugehörigkeit (Top-Konzern, eigene Ebene, Gruppengröße) und die
**gruppenweiten** Kennzahlen (Anzahl Firmen, Umsatz 12 M, offene Pipeline, offene Cases) —
identisch für jedes Gruppenmitglied, unabhängig von der Ebene.

## Ausgangslage (verifiziert, nicht geschätzt)

SCRUM-521 („Group Revenue Roll-up") ist seit 10.12.2026 in **Prod** und liefert bereits:
`ParentId`-Hierarchie-Aggregation, Own-/Teilbaum-Figuren, Key-Account-Markierung mit
Schwellenwert, Zyklus-Guard, asynchrone Queueable-Recalc-Kette, Nightly-Recalc (03:00),
Report `Schluesselkunden_Gruppen` + eigenen Report-Type. **SCRUM-538 ist kein Greenfield,
sondern eine Semantik- und Umfangserweiterung desselben Strangs.** Alle Befunde aus den
SCRUM-521-Notizen (ParentId statt ParentAccountId, Merge-Mechanik, SYSTEM_MODE unter API 67,
DML-Chunk 50, Report-Type nötig) gelten unverändert und werden hier nicht wiederlegt.

---

## ADR-1: Apex, kein Flow

Rekursion über beliebig tiefe Hierarchien, Cross-Objekt-Aggregation (Opportunity, Case →
Account → Ahnenkette), Zyklusverhinderung, asynchrone Bulk-Verarbeitung, Nightly-Scheduling,
Rangbildung über alle Gruppen: **Flows rekurrieren nicht und haben keine Chaining-Semantik.**
Haus-Default Apex bei nicht-trivialer Logik. apiVersion 67.0 (`sfdx-project.json`).
Der bestehende Strang (`GroupRollupService` & Co.) wird **erweitert**, nicht neu geschrieben.

## ADR-2: Hierarchie = bestehende `ParentId`-Beziehung, kein eigenes Zuordnungsobjekt

Kandidaten waren (a) Standard-`ParentId`, (b) eigenes Objekt `Group_Membership__c`,
(c) Cross-Object-Formula-Feld. Entscheidung: **(a)**.
- Der komplette live gegangene Rollup (Trigger, Guard, Service, Nightly, Report-Type, PS) hängt an
  `ParentId`. Ein paralleles Objekt würde die Pflege dual und die Zahlen voneinander abweichen lassen.
- „Tochtergruppe wandert" ist bei `ParentId` ein einziges Feld (`ParentId` umhängen) — genau das
  Operationale, das das Datenteam lädt.
- Org-Fakt: das Feld heißt in diesem Org **`ParentId`**, nicht `ParentAccountId`
  (SCRUM-521, zwei Routen verifiziert). Alle Formeln/SOQL/Trigger verwenden `ParentId`.
- Kosten von (a): `ParentId` ist ein Standardfeld mit Bestandsdaten — die Erstbestückung füllt
  nur Figuren, keine Struktur (Struktur pflegt das Datenteam). Siehe „Offene Punkte".

## ADR-3: ⚠️ Semantik-Konflikt zu SCRUM-521 Rev 2 — zwei Feldfamilien statt Umsemantisierung

**Der Befund, der dieses Design prägt:** SCRUM-521 **Rev 2** hat `Group_Won_Revenue_12M__c` und
`Group_Open_Pipeline__c` am 10.12.2026 auf **Teilbaum-Wert pro Account** umgestellt
(User-Punkt 1; technische AC 2: „Tochter zeigt IHREN Teilbaum, **nicht** die Gruppensumme").
SCRUM-538 (18.12.2026) fordert das explizite Gegenteil: „Die Zahlen müssen für jedes
Gruppenmitglied identisch sein … a rep looking at any subsidiary should see the same group
figures as someone looking at the parent."

Beide Anweisungen sind benutzerseitig und widersprüchlich. Eine stillschweigende Umsemantisierung waere die
schlechteste Option: SCRUM-521 ist in Prod released, seine Testklassen und die E2E-Spec
asserten den Teilbaum-Wert.

**Entscheidung: beide Begriffe bekommen ein eigenes Feld.**

| Konzept | Feld(er) | Bedeutung |
|---|---|---|
| **Gruppe** (SCRUM-538) | `Group_Won_Revenue_12M__c`, `Group_Open_Pipeline__c` | Summe über **das gesamte Gruppenmitglied** — identisch auf jedem Mitglied |
| **Teilbaum** (SCRUM-521 Rev 2, unverändert erhalten) | **neu** `Subtree_Won_Revenue_12M__c`, **neu** `Subtree_Open_Pipeline__c` | Account + alle Nachkommen |

Begründung: (1) beide Anforderungen bleiben testbar, keine wird still außer Kraft gesetzt;
(2) die Namensebene wird wieder korrekt (`Group_*` = die Gruppe, so wie der Name sagt);
(3) der Rollup berechnet den Teilbaum bottom-up **ohnehin** als Zwischenwert — die
Subtree-Felder kosten keinen zusätzlichen SOQL/Zyklus, nur weitere Spalten im selben DML;
(4) Umkehrbarkeit: falls der User entscheidet, dass SCRUM-521 Rev 2 Vorrang hat, ist nur
Schritt 5 der Semantik anzupassen — das Feldgerüst bleibt.

**Label/Description-Delta (Pflicht, sonst ist die Umstellung für Nutzer unsichtbar):**
`Group_Won_Revenue_12M__c` → Label „Gruppenumsatz 12 M (ganze Gruppe)", Description
„Summe über alle Mitglieder der Gruppe — identisch für jedes Gruppenmitglied."
Gleiches Muster für `Group_Open_Pipeline__c`. Die neuen Subtree-Felder tragen Label
„Teilbaum-Umsatz 12 M" / „Teilbaum-Pipeline" mit Description „Diese Account und alle
Unterebenen".

## ADR-4: Algorithmus — Gruppenweite Propagation (Erweiterung von `GroupRollupService.recalc`)

Bestehender Ablauf bleibt, Schritte 3–5 ändern sich:

1. **Eigene Figuren** — unverändert 2 Aggregat-SOQL (`WITH SYSTEM_MODE`), Cutoff
   `Date.today().addMonths(-12)`, Boundary `>=` (SCRUM-521 ac1 bleibt gültig).
2. **NEU: Fallzahlen** — dritte Aggregat-SOQL pro Recalc-Aufruf:
   `SELECT AccountId, COUNT(Id) FROM Case WHERE AccountId IN :memberIds AND IsClosed = false WITH SYSTEM_MODE GROUP BY AccountId`.
   „Offen" := `IsClosed = false` (kein Status-Picklist-Wissen nötig; falls PO/User eine
   andere Definition will, ist das eine einzige Zeile — offener Punkt).
3. **Struktur** — Ahnenketten level-weise (besucht, Depth-Cap), Wurzeln, Teilbaum-BFS pro
   affected Root (besucht, Depth-Cap 50). Unverändert.
4. **Teilbaum-Summen bottom-up** — unverändert; Ergebnis = `Subtree_*` + `Descendant_Count__c`.
5. **NEU: Gruppenweite Propagation** — `groupWon = subtree[Root]`, `groupOpen = subtreeOpen[Root]`,
   `groupSize = memberCount(Root)`, `level = depthFromRoot` (Root = 1). Diese vier Werte werden
   auf **alle** Mitglieder geschrieben. `Group_Won_Revenue_12M__c` = `groupWon` für jedes Mitglied.
6. **Markierung/Percent** — unverändert Root-Basis (SCRUM-521 AC 6/6b bleibt gültig).
7. **DML** — Chunks à 50, `Database.update(..., false, AccessLevel.SYSTEM_MODE)`,
   Write-only-on-change (`moneyEq`/`numEq`), Fehler einzeln loggen.
8. **Korrektur-Log** — siehe ADR-9: `applyUpdates` sammelt statt nur zu schreiben auch die
   Drift-Paare (alt → neu) und gibt sie an den Aufrufer zurück.

**Rekursionsschutz:** Recalc-DML ändert ausschließlich Rollup-Felder, nie `ParentId` →
der Account-Trigger enqueued nicht erneut. Bestehende `hasFired`-Statik bleibt.

## ADR-5: Zyklusprüfung — Fehlermeldung mit den beteiligten Firmen

Bestehender `GroupRollupCycleGuard` (before update, Depth-Cap 20) meldet nur
`'… (Zyklus): ' + a.Name` — **eine** Firma. SCRUM-538 verlangt: „eine deutliche Fehlermeldung,
die die beteiligten Firmen nennt."

Erweiterung, ohne das Level-Walk-Verfahren zu ändern:
- Der level-weise Ahnen-Walk lädt zusätzlich `Name` mit (gleiche SOQL, eine Spalte mehr,
  `Map<Id, Id>` → `Map<Id, String> parentName`).
- Beim Walk wird der Pfad als `List<String>` mitgeführt (`A → B → C`).
- Bei Zyklustreffer: `addError('Zyklus in der Firmenhierarchie: ' + String.join(chain, ' → ')
  + ' — eine Firma darf nicht eigene Vorfahr sein (' + a.Name + ').')`
- **255-Zeichen-Limit** (Haus): wird die Kette länger, die **letzten** Namen zeigen und
  `'…'` voranstellen. Ein AddError über 255 Zeichen wirft den ganzen DML-Blocker weg.
- Legacy-Zyklen anderswo brechen weiterhin **nicht** durch (besetztes `walked`-Set) —
  nur der eigene Pfad wird gemeldet. Das bleibt so.

## ADR-6: Case-Rollup — eigener Trigger, eigener Enqueue-Pfad

`CaseOpenCountTrigger` (SCRUM-365) zählt offene Fälle pro **Kontakt**, nicht pro Account.
Es gibt **kein** Account-Feld für offene Cases. Also:
- **Neu** `GroupCaseRollupTrigger on Case (after insert, after update, after delete, after undelete)`.
  Relevanz wie beim Haus-Muster: after update nur bei Änderung von `AccountId` **oder** `Status`
  (öffen/schließen); bei Update **alt und neu** sammeln (Umhängen muss beide Gruppen treffen).
  `Case.AccountId == null` → übersprungen (kein Account, keine Gruppe) — im Klassenkopf
  dokumentiert, damit es kein stilles Loch ist.
- Der Trigger ruft **`GroupRollupEnqueuer`** auf (bestehende Queueable-Kette, Chunks à 2000 Ids,
  Verkettung) — keine eigene Aggregation im synchronen Pfad.
- **Zweiter Case-Trigger auf dem Objekt** ist Haus-Muster (Opportunity trägt ~10, Befund 3 in
  SCRUM-521-Design). Belange bleiben getrennt.

## ADR-7: Massenladung (Tausende Beziehungsänderungen)

- **Synchroner Pfad bleibt ereignislos-Aggregierung:** ein Einzel-Account-Update kostet nur
  Ahnen-Walk (≤ 20 SOQL, level-weise) + Enqueue. **Alle** Aggregation ist async. Das ist die
  Antwort auf „normale Arbeit darf nicht merkbar länger dauern" — und messbar (technische AC 8).
- **SCRUM-523 ist gemerged** (Commit `1645664`, PR #255): die O(n²)-CPU-Bombe im
  SCRUM-497-Duplicate-Guard ist gefixt. `DML_CHUNK = 50` bleibt trotzdem als Haus-Guard stehen.
- Enqueuer dedupliziert Ids über Trigger-Invocationen hinweg (bestehend) — ein Loader, der 500
  Accounts in mehreren Triggerrunden schickt, enqueued die Wurzeln einmal.
- **Grenze, die nicht verschwindet:** ein Batch, der 2000 Accounts **in einer Transaktion**
  ändert, läuft weiter durch alle Account-Trigger. Empfehlung fürs Datenteam (Release-Note):
  Ladefenster ≤ 200 Datensätze pro Transaktion. Das ist Betriebs-Doku, kein Code.

## ADR-8: Merge (Zusammenführung duplicater Accounts)

SCRUM-521 hat die Mechanik **gemessen**, und die Design-Annahme war falsch:
nach `Database.merge` ist `Account.MasterRecordId = NULL`, und **Opportunity hat gar kein
MasterRecordId-Feld**. Träger der Kompensation ist die gelöschte Detail-Zeile, die im
Trigger-Old-Map `MasterRecordId = Master` trägt.

Für SCRUM-538 gilt dieselbe Kompensation **plus**: die Gruppe, aus der der merged Account
verschwindet, muss mit `Group_Open_Cases__c`/`Group_Size__c`/`Group_Level__c` neu befüllt werden —
deshalb muss der after-delete-Handler nicht nur Opportunity-/Account-Ids, sondern auch
**Case-Ids** der gelöschten Accounts enqueuen (`SELECT AccountId FROM Case WHERE AccountId IN :deletedIds WITH SYSTEM_MODE`,
eine SOQL, nicht in einer Schleife). Echter Merge in Test-Org bleibt Nachweispflicht (SCRUM-521 ac9).

## ADR-9: Nachtlicher Abgleich mit Korrektur-Log

„Unabhängig nachrechnen" ist bei SCRUM-521 bereits erfüllt und bleibt es: der Nightly
(`GroupRollupNightlyBatch`, 03:00, `0 0 3 * * ?`) delegiert pro Chunk an
`GroupRollupService.recalc` und **liest dabei keine gespeicherten Figuren** — er rechnet aus
Opportunity/Case neu (Lehre aus SCRUM-521 ac6a: der Reeval-Batch las stored figures und war
unter Rev-2-Semantik falsch). Drifterkentennung ist damit ein Nebenprodukt: `applyUpdates` kennt
alt und neu.

**Neu: Objekt `Group_Rollup_Korrection__c`** (Custom Object, Label „Gruppen-Korrekturprotokoll"):

| Feld | Typ | Zweck |
|---|---|---|
| `Root_Account__c` | Lookup(Account) | die korrigierte Gruppe |
| `Run_Date__c` | Date | Nachlauf |
| `Corrected_Accounts__c` | Number(10,0) | wie viele Accounts drifted waren |
| `Corrected_Fields__c` | Text(255) | Kommaliste der driftenden Feld-API-Namen |
| `Detail__c` | TextArea(255) | max. 5 × „Firma: Feld alt → neu", sonst „… +N weitere" |

- **Ein Satz pro korrigierter Gruppe**, nicht pro Feld — bei einer 2000-Firmengruppe, die
  driftet, wären es sonst Tausende Sätze. „Kurzer Eintrag" ist wörtlich genommen.
- Insert nur wenn `Corrected_Accounts__c > 0`; ein Nightly ohne Drift schreibt **nichts**
  (das ist zugleich der Beweis, dass der Lauf still war).
- Schreibpfad: `Database.insert(..., false, AccessLevel.SYSTEM_MODE)` — Haus-Regel SCRUM-505:
  jeder Mechanismus-Schreibpfad braucht einen `_Write`-Permission-Set-Satz; hier SYSTEM_MODE, weil
  API 67 DML im User Mode des enqueueenden Users läuft.
- **Rangbildung** (`Group_Revenue_Rank__c`) läuft im selben Nightly nach der Aggregation
  (siehe ADR-10) — ein Lauf, ein Full-Scan.

## ADR-10: Top-20-Report — Rang-Feld statt Report-Limit

**Plattform-Befund:** Report-Metadaten kennen **kein Zeilen-Limit-Element**. Das Repo hat dafür
keine Präzedenz (`Groesste_Einbrueche` erreicht „fünf stärkste Einbrüche obenan" nur über
Sortierung + Filter). Ein `Top 20` im Report ist also **nicht darstellbar** — die 20 müssen im
Datenmodell markiert sein.

- **Neu** `Group_Revenue_Rank__c`, Number(4,0), **nur auf Root-Accounts** gesetzt:
  Rangplatz der Gruppe nach `Group_Won_Revenue_12M__c` absteigend, im Nightly über
  `SELECT Id, Group_Won_Revenue_12M__c FROM Account WHERE ParentId = null WITH SYSTEM_MODE`
  (eine SOQL, In-Memory-Sortierung, DML nur auf Roots, deren Rang kippt).
- **Neu** Report `Sales/Top20_Kundengruppen`:
  - `reportType` = `SCRUM521_Schluesselkunden_Gruppen__c` (der bestehende eigene Typ — der
    Standard-Typ `AccountList` exposet die Group-Felder nicht, gemessen in SCRUM-521)
  - Filter: `Is_Group_Root__c equals 1` **und** `Group_Revenue_Rank__c lessThanOrEqualTo 20`
  - Spalten: `Account$Name`, `Account$Group_Won_Revenue_12M__c`, `Account$Group_Size__c`,
    `Account$Group_Open_Pipeline__c` (Schema `Table$Field` des eigenen Typs, gemessen SCRUM-521)
  - `format` Summary, `scope` `organization`, `sortColumn` `Account$Group_Won_Revenue_12M__c`,
    `sortOrder` Desc, Description ≤ 255 Zeichen.
  - **⚠️ Nicht gemessen:** der Operator-Name `lessThanOrEqualTo`. `equals`/`greaterThan` sind
    Haus-geprüft, `lessThanOrEqualTo` ist hier eine **Vermutung**. Der Developer verifiziert den
    Namen gegen die Deploy-Validierung; Fallback = Checkbox `Is_Top20_Group__c` (Nightly setzt
    `rank <= 20`) + Filter `equals 1` (Haus-Form SCRUM-483, gemessen).
- **Frische:** Rang ist tagesgenau (Nightly 03:00), die Umsatz-/Pipeline-Felder ereignisgetrieben.
  Ein Report am Vormittag zeigt den Stand der Nacht — offener Punkt für PO/User.
- Report-Level-Sharing (Öffnungsberechtigung) ist **nicht** in der Quelle → Org-Step @devops-agent.

## ADR-11: Einmalige Erstbestückung zum Go-live — und was die Plattform nicht hergibt

`GroupRollupBackfillBatch` (`Database.Batchable<SObject>`, Haus-Form aus
`AccountReactivationBatch`): Full-Scan aller Accounts, Chunks à 50, ruft `recalc` → füllt **alle**
Gruppenfelder auf allen Bestandsaccounts. Idempotent, write-only-on-change.

**Vier Nebenpflichten, die der Backfill hat — jede ist eine eigene technische AC:**

1. **Trigger-Nebenwirkung.** Ein Account-Update durchläuft **alle** Account-Trigger. Auf
   origin/master existieren vier: `AccountLockGuard` (before update, leert `Lock_Reason__c` nur
   wenn die Sperre aufgehoben wird), `AccountDataQualityTrigger`,
   `CustomerDuplicateGuardTrigger`, `GroupRollupTrigger`. Der Developer muss **jeden** davon
   klassifizieren (Ist ein Update, das nur Rollup-Felder ändert, ein No-op?) und das mit einem
   Test beweisen: Account in-guarded-Zustand (z. B. `Is_Locked__c = true` mit `Lock_Reason__c`)
   anlegen, Backfill-DML darüber, Snapshot der **fremden** Felder vor/herum, Assert: unverändert.
   Ein bloßes „der Guard läuft ja nur bei Namensänderung" ist keine Evidenz.
2. **Keine Benachrichtigungen.** Der Rollup verschickt keine E-Mail, es gibt keinen Flow/Workflow
   auf Account-Update in diesem Strang. Nachweis = der Trigger-Klassifikations-Test aus (1)
   plus `Limits.getEmailNotifications()`-Assert im Backfill-Test, falls die API im Test-Kontext
   verfügbar ist — sonst ehrlich als „nicht messbar, Grund: …" reporten.
3. **Kein Feld-History-Eintrag.** Field History Tracking muss auf **keinem** der neuen/geänderten
   Felder aktiviert sein (Default = aus). Das ist ein **Read-back vor Deploy**, keine Annahme:
   `sf sobject describe`/Setup-Check der Account-Objekt-Metadaten, Evidence in den Notizen.
4. **⚠️ „Nicht als kürzlich von einem Benutzer geändert" ist platformseitig nicht herstellbar.**
   `LastModifiedDate`/`LastModifiedById` sind Systemfelder; **jede** Apex-DML schreibt sie, es
   gibt keinen Silent-DML-Flag. Was herstellbar ist und designt wird:
   - Der Backfill läuft als **technischer User** (nicht der Account-Owner) → `LastModifiedById`
     ist ein benannter Technik-Account, nie der Besitzer.
   - Er läuft außerhalb der Kernarbeitszeit.
   - Keine Benachrichtigung, kein Feed-Eintrag, keine Feld-Historie (siehe 2/3).
   **Der PO muss diesen AC umformulieren** — Vorschlag: „Der Backfill erzeugt keine
   Benachrichtigungen und keinen Feld-Historie-Eintrag; `LastModifiedById` ist der technische
   Backfill-User, nicht der Account-Owner." Ein Tester, der den Original-Wortlaut abnimmt, kann
   den AC nicht erfüllen und wird ihn fälschen oder rot melden.

## ADR-12: Permission Sets — nur PS, nie Profil (Hausmuster SCRUM321/327/329)

Bestehende Sets werden **erweitert**, keine neuen Parallel-Sets für dasselbe Publikum:

| PS | Felder | Publikum |
|---|---|---|
| `SCRUM521_GroupFigures_Read` (erweitern) | `Own_*`, `Subtree_*` **nein** (siehe unten), `Group_Won_Revenue_12M__c`, `Group_Open_Pipeline__c`, `Descendant_Count__c`, `Is_Key_Account_Group__c`, `Is_Group_Root__c` **+ neu** `Group_Open_Cases__c`, `Group_Size__c`, `Group_Level__c` | jeder, der die Account sehen darf — **inkl. Service** |
| `SCRUM521_GroupInsights_Read` (erweitern) | `Percent_of_Threshold__c` + alle Figuren **+ neu** `Group_Revenue_Rank__c`, `Subtree_Won_Revenue_12M__c`, `Subtree_Open_Pipeline__c` | Vertrieb + Geschäftsführung |
| `SCRUM538_Group_Correction_Log` (**neu**) | Object-CRUD (Read, **kein** Delete — Haus 516/521) + Feld-FLS auf `Group_Rollup_Korrection__c` | Sales Ops + technischer Runner |

- **FLS-Einteilung nach PO-Matrix:** Umsatz und Pipeline (`Group_Won_*`, `Group_Open_Pipeline__c`,
  `Subtree_*`, Rang) **nur** Vertrieb/GF. Mitgliedschaft, Ebene, Größe, Fallzahlen **auch** Service.
  ⚠️ **Damit steht `Group_Won_Revenue_12M__c` und `Group_Open_Pipeline__c` NICHT mehr im
  `GroupFigures_Read`-Set** — sie liegen heute dort (Zeilen 17/22 der Datei) und müssen
  **entfernt** werden. Das ist eine bewusste FLS-Verschaerferung gegenueber dem bisherigen Stand; im Handoff
  explizit benennen, damit der Tester den Negativproof (Service-User sieht Umsatz = nein) fuehren kann.
- Alle Writes laufen im SYSTEM_MODE → Nutzer brauchen nur **Read**-FLS (SCRUM-521 ADR-3).
- **Zuweisung Pflicht** an CLI-User `devops-agent@cline.test` **und** menschlichen Test-Account
  `Meerwais Osmani 005WU000017tBhRYAU`, Read-back über `PermissionSetAssignment`
  (Join-Feld ist `PermissionSet.Name`, nicht `PermissionSetName`). Befund 382/386/388/390/398/421.
- `scripts/fls-gate.py` ist klassenlevel: eine Testklasse, die neue Felder anfasst, braucht
  `System.runAs(` — sonst wird der Org-Job rot.

## Sharing-Modell

**Keine Auswirkung.** Keine OWD-Änderung, keine Sharing Rules, keine Rollen- oder Hierarchieaenderung.
Gruppendaten sind dort sichtbar, wo die Account selbst sichtbar ist (PO-Vorgabe). Account-OWD =
Public Read/Write (gemessen SCRUM-457) → der Rollup sieht hierarchieweit; Restriktion ausschließlich
über FLS. Explizit: „no impact".

---

## Felder (Account) — exakte Namen

| API-Name | Typ | Status | Bedeutung |
|---|---|---|---|
| `Own_Won_Revenue_12M__c` | Currency | besteht, unverändert | eigene won-Umsätze 12 M |
| `Own_Open_Pipeline__c` | Currency | besteht, unverändert | eigene offene Pipeline |
| `Group_Won_Revenue_12M__c` | Currency | besteht, **Semantik + Label/Description ändern** | Gruppenweite Summe, alle Mitglieder |
| `Group_Open_Pipeline__c` | Currency | besteht, **Semantik + Label/Description ändern** | Gruppenweite Pipeline, alle Mitglieder |
| `Descendant_Count__c` | Number | besteht, unverändert | eigene Nachkommen (Teilbaumgröße − 1) |
| `Is_Key_Account_Group__c` | Checkbox | besteht, unverändert | Root-Basis-Markierung |
| `Percent_of_Threshold__c` | Number(5,1) | besteht, unverändert | Root-Summe / Threshold × 100 |
| `Is_Group_Root__c` | Checkbox (Formula `ISBLANK(ParentId)`) | besteht, unverändert | Report-Filter „eine Zeile pro Gruppe" |
| `Subtree_Won_Revenue_12M__c` | Currency 18,2 | **neu** | Teilbaum-Wert (SCRUM-521 Rev 2) |
| `Subtree_Open_Pipeline__c` | Currency 18,2 | **neu** | Teilbaum-Wert (SCRUM-521 Rev 2) |
| `Group_Open_Cases__c` | Number(10,0) | **neu** | offene Cases über die ganze Gruppe |
| `Group_Size__c` | Number(10,0) | **neu** | Anzahl Firmen in der Gruppe **inkl. Top-Firma** |
| `Group_Level__c` | Number(3,0) | **neu** | eigene Ebene unterhalb des Top-Konzerns, Top = 1 |
| `Group_Revenue_Rank__c` | Number(4,0) | **neu** | Rangplatz nach Gruppenumsatz, **nur Root** |

- Currency-Precision 18,2 = `Opportunity.Amount` (Describe, gemessen SCRUM-521). Bestehende
  Felder: Precision **nicht** ändern.
- `Group_Size__c` zählt die Top-Firma mit (Definition steht so im Feld; falls PO/User
  Nachkommen ohne Root meint, ist das eine Zeile Code + eine Zeile Test).
- **Kollisionscheck Pflicht:** `Is_Key_Account__c` existiert bereits (SCRUM-471) — nicht umwidmen.

## Klassen / Trigger / Objekte

| Artefakt | Aktion |
|---|---|
| `GroupRollupService.cls` | erweitern: Case-Aggregat, Gruppen-Propagation, Subtree-Felder, Drift-Sammlung für das Log |
| `GroupRollupEnqueuer.cls` | erweitern um öffentlichen Einstieg für Case-abgeleitete Account-Ids |
| `GroupRollupCycleGuard.cls` | erweitern: Pfad-Namen in der AddError-Meldung (≤ 255 Zeichen) |
| `GroupRollupNightlyBatch.cls` | erweitern: Korrektur-Log + Rangbildung |
| `GroupCaseRollupTrigger.trigger` | **neu** (after insert/update/delete/undelete on Case) |
| `GroupRollupBackfillBatch.cls` | **neu** (Einmalige Erstbestückung) |
| `Group_Rollup_Korrection__c` + 5 Felder | **neu** |
| `Account`-Felder (4 neu, 2 Label/Description) | **neu/Änderung** |
| `Sales/Top20_Kundengruppen.report-meta.xml` | **neu** |
| `SCRUM521_Schluesselkunden_Gruppen.reportType-meta.xml` | erweitern (neue Felder in den Typ aufnehmen) |
| `Account-Account Layout.layout-meta.xml` | Delta: `Group_Size__c`, `Group_Level__c`, `Group_Open_Cases__c` |
| `SCRUM521_GroupFigures_Read` / `..._GroupInsights_Read` | erweitern/**verschärfen** (ADR-12) |
| `SCRUM538_Group_Correction_Log.permissionset-meta.xml` | **neu** |

**Layout-Regel (Befund 468/469):** nur das Delta auf die **master**-Datei legen. Ein
org-retrieved Layout committet Test-Org-only-Felder und macht den Prod Drift Gate rot.
Lightning-Placement ist **kein** Repo-Artefakt → Org-Step @devops-agent.

## Governor-Limits & Bulk

- **Sync-Pfad:** Ahnen-Walk level-weise (≤ Depth-Cap 20 SOQL, Budget mit allen anderen
  Triggern geteilt), kein SOQL in Schleifen, Enqueue statt Aggregation.
- **Async-Pfad:** genau **3** Aggregat-SOQL pro Recalc-Aufruf (won, open, cases) + level-weise
  Struktur/SUBTREE-Walks + Rang-SOQL im Nightly. Alle mit `WITH SYSTEM_MODE`.
- **DML-Chunk 50**, **Job-Chunk 2000 Ids** mit Verkettung, Write-only-on-change.
- **Depth-Caps:** Zyklus-Guard 20 (sync), Service 50 (async) — unverändert begründet
  (geteiltes 100-Query-Budget).
- **Skala 2000+:** correctness-Beweis über einen Test, der eine Gruppe mit > 2000 Accounts
  aufbaut (`ac20_groupOf2000…`) — Accounts in Chunks ≤ 50, Opportunities bewusst knapp
  (~200), Assertion: Root- und Blatt-Wert identisch, `Group_Size__c` = 2001.
  **Sollte die Testplattform die Skala nicht tragen** (CPU/Zeit), ist der Fallback **nicht**
  „Test kleiner, AC trotzdem erfüllt", sondern: Skala in Test-Org per Datenladung messen
  (Evidence: `AsyncApexJob`-Zeile + SOQL-Read-back) und im Report **nennen**, was im Test
  nicht messbar war.
- **„Nicht merkbar langsamer":** messbar statt stopwatch-basiert — Test misst
  `Limits.getQueries()`/`Limits.getDmlRows()` um ein Einzel-Account-Update **nach** dem
  Aufbau der 2000er-Gruppe und assertiert eine Obergrenze. Ein „füühlt sich schnell an" ist
  keine AC.

## Technische Acceptance Criteria (Developer/Tester)

1. **Gruppenweite Identität:** Holding → Tochter → Enkeltochter: alle drei zeigen
   **dieselben** `Group_Won_Revenue_12M__c`/`Group_Open_Pipeline__c`/`Group_Size__c`;
   `Group_Level__c` = 1/2/3; `Descendant_Count__c` bleibt Teilbaum-Zählung.
2. **Teilbaum-Erhalt (SCRUM-521 Rev 2):** `Subtree_*` zeigt weiterhin den Teilbaumwert der
   Tochter — beide Semantiken nebeneinander belegt (Gegenproof zu AC 1).
3. **Wanderung:** Tochter inkl. Teilbaum von Gruppe A → B: A und B unmittelbar danach korrekt
   (`Group_Size__c`, Figuren, Levels beider Gruppen).
4. **Selbstständigkeit / neuer Parent:** Firma wird eigenständig (ParentId = null) bzw. hängt
   unter neuem Parent → Level, Größe und Figuren korrekt in **allen** betroffenen Gruppen.
5. **Zyklus:** direkter Self-Parent **und** indirekter 3-stufiger Zyklus abgelehnt;
   Meldung nennt **alle** beteiligten Firmennamen in Kettenform und bleibt ≤ 255 Zeichen.
   Legitimes Re-Parenting succeeds (Gegenproof).
6. **Massenladung:** ≥ 200 Account-Beziehungsänderungen in mehreren Triggerrunden → alle
   betroffenen Gruppen korrekt, kein Limit-Verstoß, Enqueuer deduppt.
7. **Merge:** echter `Database.merge` (Detail → Master, Kind-Account + Opportunity) →
   Master-Gruppe **und** alte Gruppe korrekt, inkl. `Group_Open_Cases__c`-Kompensation
   über den after-delete-Pfad.
8. **Sync-Pfad-Kosten:** `Limits.getQueries()` um ein Einzel-Account-Update innerhalb einer
   2000er-Gruppe unterhalb der im Test festgelegten Obergrenze.
9. **Skala:** AC-Text aus ADR-7/Governor (2000+), inkl. der Fallback-Regel „nennen, was nicht
   messbar war".
10. **Nightly + Log:** einen Absicht-Drift zustand erzeugen (gespeicherte Zahl absichtlich falsch) →
    Nightly-Lauf korrigiert **und** schreibt genau einen `Group_Rollup_Korrection__c`-Satz mit
    Root, Feldliste, alt → neu. Lauf **ohne** Drift schreibt **null** Sätze (No-op-Beweis nach
    Haus-Muster SCRUM-521 ac14: der Nachweis muss eindeutig dem Nightly zugeschrieben werden —
    **kein** Config-DML im selben Fenster, sonst kontaminiert der Reeval-Batch).
11. **Rang + Report:** > 20 Gruppen mit Umsatz → genau 20 Zeilen im Report, Sortierung absteigend.
12. **FLS-Positiv/Negativ:** Sales-User sieht Umsatz/Pipeline/Rang; Service-User sieht
    `Group_Open_Cases__c`/`Group_Size__c`/`Group_Level__c` und bekommt
    `getDescribe().isAccessible() == false` auf `Group_Won_Revenue_12M__c`
    (Haus-Regel 430/470: Describe-Assert, **nicht** try/catch-SELECT).
13. **SYSTEM_MODE-Probe:** User nur mit Read-PS ändert eine Opportunity → Job läuft,
    Figuren landen, kein FLS-Fehler (SCRUM-521 AC 8 bleibt gültig).
14. **Backfill-Nebenwirkungen:** die vier Pflicht-Nachweise aus ADR-11 (Trigger-No-op-Snapshot,
    keine Benachrichtigung, keine Feld-Historie, technischer User als `LastModifiedById`).
15. **Regression:** bestehende Account-/Opportunity-/Case-Trigger laufen weiter
    (betroffene Testklassen mitlaufen; `SCRUM442AccountRollupTest`,
    `SCRUM416OpenOpportunityRollupTest`, `SCRUM365*` sind die ersten Kandidaten).

## Testklassen

- `GroupRollupServiceTest` — erweitern: AC 1–4, 6, 9, 10, 11 (bestehende ac2/ac3 migrieren auf
  `Subtree_*`, neue Methoden für die Gruppen-Identität).
- `GroupRollupTriggerTest` — erweitern: AC 3, 5 (Namenskette), 7 (Merge inkl. Case-Kompensation).
- `SCRUM521_GroupFiguresFlsTest` — erweitern: AC 12, 13 (bestehende 7 Methoden bleiben grün).
- **Neu** `SCRUM538_GroupCaseRollupTest` — Case-Trigger: Zuordnung, Umhängen, Schließen,
  AccountId = null, Merge-Kompensation.
- **Neu** `SCRUM538_BackfillTest` — AC 14 (vier Nachweise).

Haus-Testform (SCRUM-521-Notizen, unverändert gültig): Setup-DML first (User + PSA),
Business-DML in `runAs(admin())`, Service-Call im Read-PS-User-Kontext, **ein**
`startTest`/`stopTest`-Paar pro Methode, Fixture-Namen und -Cities deutlich unterschiedlich
(Prod-Duplicate-Regel, SCRUM-526-Lehre: Test-Org-Grün ≠ Prod-Validierungs-Grün).

## Manifest-/Deploy-Phasen (Hausmuster scrum516/521)

- `manifest/scrum538-phase1-fields.xml` — Account-Felder (4 neu + 2 Label/Description),
  `Group_Rollup_Korrection__c` + Felder, Layout-Delta.
- `manifest/scrum538-phase2-report.xml` — Report + Report-Type-Delta.
- `manifest/scrum538-phase3-apex-ps.xml` — Klassen, Trigger, PS.

Deploy-Reihenfolge: `sf project deploy start --dry-run` (Probe) → echtes Deploy
`--test-level NoTestRun` → Testklassen **einzeln** per `sf apex run test --tests <Klasse>`
(ein breiter Run pro Org gleichzeitig, Befund 394).

## Offene Punkte (blockieren die Implementierung NICHT — mit Ausnahme von ⚠️-Punkt 1)

1. ⚠️ **AC „nicht als kürzlich von einem Benutzer geändert" ist platformseitig nicht erfüllbar**
   (ADR-11.4). **@po-agent**: AC umformulieren nach dem Vorschlag, sonst ist AC 14 für den
   Tester eine Lüge. Die Implementierung läuft trotzdem an.
2. **SCRUM-521-Rev-2-Semantik vs. SCRUM-538** (ADR-3): Design erhält beide über zwei
   Feldfamilien. **@user/@po-agent**: bitte bestätigen, dass `Group_*` künftig gruppenweit
   bedeutet — ist dem nicht so, ist nur Semantik-Schritt 5 anzupassen.
3. **Definition „offener Case"** = `IsClosed = false` (ADR-4.2). Wenn Service eine andere
   Definition will (z. B. ohne „Closed" aber mit „Resolved"), ist das eine Zeile.
4. **`Group_Size__c` zählt die Top-Firma mit** (ADR-Felder). Falls anders gewollt: eine Zeile.
5. **Report-Operator `lessThanOrEqualTo`** ist nicht gemessen (ADR-10) — Developer verifiziert
   gegen die Deploy-Validierung, Fallback benannt.
6. **Rang-Frische** tagesgenau (ADR-10). Falls Management Tageszeiten will, muss die Rangbildung
   in den ereignisgetriebenen Pfad — dann kostet sie jeden Recalc.
7. **Bestandsstruktur:** das Design füllt Figuren, **nicht** die Hierarchie. Wenn zum Go-live
   Hierarchie-Beziehungen geladen werden sollen, ist das ein eigener Schritt des Datenteams
   (Launch-Plan), kein Code-Artefakt. **@po-agent** bitte klären.
8. **Org-Steps (@devops-agent beim Prod-Release):** PS-Zuweisung (Read an alle Sales **und
   Service**-User, Insights an Vertrieb/GF, Log-PS an Sales Ops), Report-Level-Sharing,
   Lightning-Record-Page-Placement, `System.schedule` des Nightly (bestehend, 03:00) und der
   einmalige Backfill-Lauf als Release-Schritt.

---

Übergabe: Story geht an @developer-agent, Spalte „In Bearbeitung".
Build-Spec: dieses Dokument (Commit-SHA im Jira-Kommentar).