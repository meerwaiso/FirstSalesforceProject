# SCRUM-562 — Design: Rahmenverträge (zugesagtes Jahresvolumen + Discount-Level)

Architect: architect-agent · Stand 2026-12-24 · Survey gegen `origin/master@e227213`
Auftrag: PO-Kommentar 25032 (CRUD/FLS, Sharing, Layouts) + Ticket-Description (Scope 1–10).
**Nutzerbestätigungen vom 24.12. (Spec v2):** (1) Midpoint-Risiko = **unter 40 %** der Zusage — 45 % ist „nur leicht hinterher“ und warnt nicht; der Wert muss **leicht änderbar** sein → Custom-Metadata-Config (ADR-11 v2). (2) Rabatt über Level = **Freigabe mit Begründung, kein Hardblock** — exakt der 509-Pfad (ADR-6).

## Ziel
Rahmenverträge mit zugesagtem Jahresvolumen und Discount-Leveln als Datenmodell erfassen, den Volumenfortschritt aus gewonnenen Chancen (gruppenweit, mit Ausnahmen) automatisch berechnen, Rabatte über den bestehenden Freigabeprozess absichern und Owner/Manager früh warnen.

## ADRs (Entscheidungen)

1. **Apex, kein Flow.** Volumen-Recalc = gruppenbewusste Teilbaum-Matchung + Ausnahmen + Levelermittlung + Bulk-Verarbeitung + Cross-Object-Neuberechnung → Zweig Komplexität und Evolutionshäufigkeit sprechen klar für Apex (Haus-Regel: Flow nur für einfache, deklarative Fälle; Flows haben hier wiederholt Deploy-/Schema-Probleme gemacht). Keine Rollup-Summary-Felder: sie können weder Ausschlüsse noch Level-Logik ausdrücken.
2. **Vier neue Custom Objects, keine neuen Felder auf Standard-Objekten** (PO-Annahme bleibt): `Rahmenvertrag__c`, `Rahmenvertrag_Stufe__c` (MD), `Rahmenvertrag_Ausnahme__c` (MD), `Rahmenvertrag_Historie__c` (MD). Chance-Seite nutzt bestehende Felder (`Amount`, `CloseDate`, `StageName`, `AccountId`, `Discount_in_Pct__c`, 509-Felder).
3. **Gruppenumfang über `Account.ParentId`** (Haus-Gruppenbaum SCRUM-521: der Rollup-Job „walks up to the root"). gedeckte Konten = Teilbaum von `Vertrag.Kunde__c` **minus** Teilbäume ausgeschlossener Konten (`Rahmenvertrag_Ausnahme__c`). Ausschluss eines Subsidiary entfernt auch dessen Unterbau (Business-lesart: „eine Tochter ist nicht Vertragsgegenstand" — ⚠️ nicht nutzerbestätigt, nicht blockierend).
4. **Recalc asynchron, Trigger dünn** (Haus 521): Opportunity-Trigger → Enqueuer → **ein** Queueable pro Trigger-Kontext (deduplizierten Konten/Verträgen). Import von tausenden Chancen bleibt schlank. Vertragsseitige Events (Vertrag-Änderung, Stufe, Ausnahme) reihen direkt Recalc-Jobs ein.
5. **Sharing: OWD `Public Read Only` auf `Rahmenvertrag__c`, Vertraulichkeit über FLS.** PO-Kommentar 25032 verlangt: Service sieht Existenz, „enforced through field-level security, not record sharing". Public-Read-Only erfüllt das ohne nicht verifizierbare Org-Voraussetzungen (Public Groups/Sharing Rules). Trade-off (dokumentiert, ⚠️-Befund): Sales-Collegen können auch Verträge fremder Reps öffnen — Beträge bleiben damit innerhalb der Grenze „nicht außerhalb von Sales und Management" (PO-Klassifizierung). Strengere Lesart („nur eigene Kunden") wäre OWD Private + Sharing-Mechanik, deren Org-Zustand (Rollen!) vorher zu messen wäre.
6. **Freigabe über den bestehenden SCRUM-509-Pfad, kein zweiter Gate-Trigger.** „Rabatt über dem vereinbarten Level darf nicht einfach durchgehen" = vierte Freigabe-Quelle in `DiscountApprovalService`: gedeckter laufender Vertrag existiert UND `Discount_in_Pct__c > Gueltiger_Rabatt_Prozent__c` → `needsApproval` = true. Damit laufen Auto-Anlage des `Discount_Request__c`, Close-Won-Gate (`addError`), Invalidierung bei Änderung (AC8) und Entscheidung mit `Decision_By__c`/`Decision_Comment__c` (Begründungspflicht) unverändert über den 509-Lifecycle. Ein separater Guard-Trigger würde zwei Auto-Anlage-Pfade auf dieselbe Chance lassen — verworfen.
   - **Config-Fallback:** `DiscountApprovalHandler` springt heute bei fehlendem `Discount_Approval_Config__c`. Die Vertragsgate-Bewertung darf davon nicht abhängig sein: ohne Config gilt mindestens das Close-Won-Block (addError mit Vertragshinweis). Existenz der Config = Org-Readback-Step.
   - **Nutzerbestätigt 24.12.:** Approval statt Hardblock — genau dieser Weg: Entscheidung über den 509-Request-Lifecycle (`Decision_By__c` = Manager-Routing aus 509, Begründung in `Reason__c`/`Decision_Comment__c`). Kein Hardblock.
7. **Change-Historie über eigenes Objekt, nicht Field History Tracking.** FHT bildet Zeilen-Ergänzungen/-Löschungen von Stufen nicht ab („manchmal … ein Level hinzukommt"). `Rahmenvertrag_Historie__c` (MD) schreibt ein Trigger: wer (standard `CreatedBy` = agierender User), wann (standard `CreatedDate`), welches Feld/Level (`Feld__c`), alt → neu (`Alt_Wert__c`/`Neu_Wert__c`). Getrackt werden nur **Bedingungen**: `Zugesagtes_Volumen_EUR__c`, `Start_Datum__c`, `Ende_Datum__c`, Stufen-Zeilen (Anlage/Änderung/Löschung). System-Recalc-Felder (`Erreichtes_*`, Level-/Rabatt-Felder, Marker) werden NICHT getrackt → kein Rauschen, und der Vergleich old-vs-new auf getrackten Feldern macht Recalc-Updates historieneutral.
8. **Renewal = Nachfolgevertrag + Gate.** „Nach Ablauf darf niemand mehr ändern" (Lock Guard) verbietet Verlängerung am selben Datensatz → Erneuerung ist ein neuer Vertrag mit `Vorgaenger_Vertrag__c`. Gate (vor Insert + vor Update bei `Ende_Datum__c`-Erhöhung): Wenn Vorgänger `Erreichtes_Volumen_EUR__c < Zugesagtes_Volumen_EUR__c` → `Erneuerungs_Entscheidung_Von__c` UND `Erneuerungsbegruendung__c` Pflicht. Identitätsprüfung „Vertriebsleiter entscheidet": Entscheider muss der über Haus-Kette (555 ADR-3: Mapping → `ManagerId`) aufgelösten Manager des Owners sein — **strikt, wenn auflösbar; Fallback: beliebiger Entscheider + Begründung bleibt Pflicht**, wenn keine Manager-Daten existieren (SCRUM-467-Lektion: nicht raten, Datenstand vom Developer in Test-Org messen; welcher Zweed testbar ist, steht dann fest).
9. **Lock nach Ablauf.** Vor-Update-Guard auf Vertrag: `old.Ende_Datum__c < Today` → jedes Update `addError`. Kind-Guards (Stufe/Ausnahme): insert/update/delete gesperrt, wenn Parent abgelaufen. Vor-Delete-Guard: abgelaufene Verträge nicht löschbar (Audit). Recalc **überspringt** abgelaufene Verträge → Summen frieren ein.
10. **Benachrichtigung Haus 553/555:** `RahmenvertragNotifier` (FeedItem + Inline-Mail mit Limit-Check, SYSTEM_MODE, `@TestVisible sentInTest`), Empfänger = Owner + Manager (Auflösung wie ADR-8). Zwei Batches (je eine Klasse, Chunk 50) + ein Scheduler; `System.schedule` = Laufzeit-Org-Step (keine Cron-Metadata). Dedup über Marker-Datetime-Felder; **Marker-Reset, wenn `Zugesagtes_Volumen_EUR__c` steigt** (neue Basis → neu warnen).
11. **`Ist_Gefaehrdet__c` als Apex-gepflegtes Boolean-Feld** (Batch + Recalc), kein Formel-Feld (Report braucht nur „aktuell genug“, täglich). **Schwelle v2 (Nutzer 24.12.): unter 40 % der Zusage am Midpoint** — strikt `<`, d. h. 40 % genau warnt nicht, 45 % warnt nicht. „Wert später leicht änderbar“ → **Custom Metadata Type** `SCRUM562_WarnConfig__mdt` (Single-Record `Standard`; Felder `Gefaehrdung_Schwelle_Prozent__c` Number(5,2) default 40 und `Erneuerungserinnerung_Tage__c` Number(3,0) default 90 — 90 Tage mitgebündelt, Haus-Präzedenz: 509 hält Schwellen-Tage in der Config). Haus-Muster 428: Record per Source deploybar (`customMetadata/SCRUM562_WarnConfig__mdt.Standard.md-meta.xml`) → Default ist mit dem Deploy in der Org, **kein Org-Step**; Änderung später ohne Deploy über Setup → „Manage Records“. **Eine Lesestelle:** im Service (im Stand `4e70c82` hart `AT_RISK_FRACTION = 0.5` in `RahmenvertragVolumeService` → wird `DEFAULT_AT_RISK_FRACTION = 0.4` als Fallback plus Config-Query; Wert 40 → Fraction /100 an einer Stelle). Konsumenten: `RahmenvertragRiskBatch` (Kandidatenfilter + Meldungstext) und `computeRisk` (Recalc) — alle über dieselbe Lesestelle, damit Flag und Warnung nie divergieren. Tests: `@TestVisible`-Seam für die Schwelle (Haus-Muster `chunkCount`/`sentInTest`), damit die Testlogik nicht von der MDT-DML-Sichtbarkeit im Test-Kontext abhängt.
12. **FLS-Shapes:** Service-PS erhält object-read auf `Rahmenvertrag__c` und fieldPermissions NUR auf unkritischen, nicht-required Feldern (praktisch: keine — required-Felder Kunde/Start/Ende sind per object-CRUD sichtbar; Name ist Standard). Alle kritischen Felder (Beträge, Rabatt, Level, Fehl betrag, Gefährdung, Erneuerungs-Entscheidung/Begründung, Marker, `Vorgaenger_Vertrag__c`) bekommen **keinen** Eintrag in der Service-PS. Da FLS-Defaults neuer Felder nicht vorhersehbar sind (Haus-Befund 430), verlangt der Design-Standard einen **negativen FLS-Test** (runAs im Service-Kontext: `getDescribe().isAccessible() == false` auf kritische Felder, Haus `SCRUM451WartungsvertragFlsTest`/SCRUM382-Form) — falls Org-Defaults leaken, ist das ein Deploy-Blocker und der FLS-Weg ist eskalationspflichtig, nicht „funktioniert schon".
13. **Mechanismus-Schreibpfade (Haus 505-Lektion):** DML läuft im FLS-Modus des agierenden/laufenden Users. Deshalb: Sales-PS hat Edit auf ALLE Vertragsfelder (inkl. systemgepflegter Marker/Fortschritt — manueller Missbrauch bleibt, wird vom nächsten Recalc korrigiert; nicht scope-pflichtend), und **beide Org-User** (Test-Org: `devops-agent` + Meerwais Osmani; Prod: `devops-agent@cline.de` + Meerwais) erhalten beide PS — damit ist jeder Pfad (Trigger-Kontext Sales-User, Queueable-Runner, Scheduler-Runner) abgedeckt. Historie-Inserts laufen im Trigger-Kontext des Editors → Sales-PS braucht object-create + Feld-Edit auf `Rahmenvertrag_Historie__c`.

## Datenmodell

### `Rahmenvertrag__c` (sharingModel PublicReadOnly — Enum-Wert vor Deploy gegen metadataRegistry verifizieren)
| Feld | Typ | Pflicht | Pflege |
|---|---|---|---|
| `Kunde__c` | Lookup(Account) | ja | User |
| `Start_Datum__c` | Date | ja | User |
| `Ende_Datum__c` | Date | ja | User (Erhöhung → Renewal-Gate) |
| `Zugesagtes_Volumen_EUR__c` | Currency(16,2)¹ | ja | User |
| `Vorgaenger_Vertrag__c` | Lookup(Rahmenvertrag__c) | nein | User (Renewal) |
| `Erneuerungs_Entscheidung_Von__c` | Lookup(User) | cond. | User (Gate) |
| `Erneuerungsbegruendung__c` | TextArea(255)¹ | cond. | User (Gate) |
| `Erreichtes_Volumen_EUR__c` | Currency(16,2)¹ | nein, default 0 | **System (Recalc)** |
| `Aktive_Stufe_Nr__c` | Number(3,0) | nein, default 0 | **System (Recalc)** |
| `Gueltiger_Rabatt_Prozent__c` | Percent(5,2) | nein | **System (Recalc)** |
| `Fehlbetrag_Bis_Naechste_Stufe_EUR__c` | Currency(16,2)¹ | nein | **System (Recalc)** |
| `Ist_Gefaehrdet__c` | Checkbox | nein, default false | **System (Batch/Recalc)** |
| `Risikowarnung_Gesendet_Am__c` | DateTime | nein | **System (Batch)** |
| `Erneuerungserinnerung_Gesendet_Am__c` | DateTime | nein | **System (Batch)** |

¹ Shape exakt aus Haus-Referenz `objects/Goodwill_Geste__c/fields/Wert_Euro__c.field-meta.xml` übernehmen (precision/scale), TextArea-Länge an `Referenzanfrage__c.entscheidung_begruendung__c`-Haus anlehnen.

Guards (Apex, `RahmenvertragHandler`): `Ende > Start`; `Zugesagt > 0`; Lock nach Ablauf (ADR-9); Renewal-Gate (ADR-8); `Vorgaenger` darf Zykel erzeugen → checken, dass kein Zykel entsteht (Vorgänger-Kette darf nicht auf sich selbst treffen).

### `Rahmenvertrag_Stufe__c` (MD → Vertrag, Cascade Delete)
`Stufe_Nr__c` Number(3,0) Pflicht ≥1 · `Schwelle_EUR__c` Currency Pflicht ≥0 (erste Stufe typ. 0) · `Rabatt_Prozent__c` Percent(5,2) Pflicht >0.
Guard: nach `Stufe_Nr` sortiert streng aufsteigende Schwellen (keine Duplikate). Level gilt ab Schwelle; „erreichter Level" = höchste Stufe mit `Schwelle <= Erreichtes`.

### `Rahmenvertrag_Ausnahme__c` (MD → Vertrag)
`Account__c` Lookup(Account) Pflicht. Semantik: Account + Teilbaum zählt nicht mit (ADR-3). Kein Subtree-Validierungsgebot bei Anlage (Vorab-Ausschluss erlaubt; nicht-deckende Zeile ist wirkungslos, nicht falsch).

### `Rahmenvertrag_Historie__c` (MD → Vertrag)
`Feld__c` Text(80) · `Alt_Wert__c` Text(255) · `Neu_Wert__c` Text(255). `CreatedBy`/`CreatedDate` = wer/wann (Trigger-Kontext). Nur durch Trigger befüllt; für Sales/Manager object-read+create, **keine** user-seitige Edit/Delete-Berechtigung; Service-PS: kein Zugriff.

## Komponenten (Dateien, alle unter `force-app/main/default/`)

1. **Objekte+felder**: `objects/Rahmenvertrag__c/`, `objects/Rahmenvertrag_Stufe__c/`, `objects/Rahmenvertrag_Ausnahme__c/`, `objects/Rahmenvertrag_Historie__c/` (+ `sharingModel` in object-meta; Tab `tabs/Rahmenvertrag__c.tab-meta.xml` in Haus-Form).
2. **Trigger** (dünn, je eine Klasse Handler — Haus „ein Trigger pro Objekt"):
   - `triggers/RahmenvertragTrigger.trigger` (Vor insert/update/delete: Renewal-Gate, Lock, Historie-Diff, Recalc-Enqueue bei Bedingung-Änderung) → `classes/RahmenvertragHandler.cls`
   - `triggers/RahmenvertragStufeTrigger.trigger` (Vor insert/update/delete: Parent-Lock, Schwellen-Guard, Historie, Recalc-Enqueue)
   - `triggers/RahmenvertragAusnahmeTrigger.trigger` (Vor update/delete: Parent-Lock; Recalc-Enqueue bei Änderung)
   - `triggers/RahmenvertragVolumeTrigger.trigger` on Opportunity (nach insert/update/delete/undelete; relevante Felder: `AccountId`, `Amount`, `CloseDate`, `StageName`) → `classes/RahmenvertragVolumeEnqueuer.cls`
3. **Recalc**: `classes/RahmenvertragVolumeService.cls` (deckende Verträge + Teilbaum/Ausnahmen + Summe won-deals im Term + Level-/Fehlbetrag-/Gefährdung-Ermittlung; abgelaufene Verträge überspringen) + `classes/RahmenvertragVolumeRecalcJob.cls` (Queueable, nimmt deduplizierten Konto-/Vertrags-Ids entgegen). Ein Account-SOQL (Baum), eine Stufe-SOQL, pro betroffenem Vertrag EIN Aggregate-SOQL (`SUM(Amount) GROUP BY AccountId`, Filter `IsWon AND AccountId IN covered AND CloseDate BETWEEN start AND end`) — keine SOQL in Schleifen über Konten. **Backfill** (Scope 10): Recalc bei Vertrags-Insert deckt bereits gewonnene Deals innerhalb des Terms ab — separater Backfill-Batch entfällt; Test deckt es ab (Vertrag anlegen, der Existing-Won-Deals enthält → Summe stimmt).
4. **Freigabe-Integration (ADR-6)**: Erweiterung von `classes/DiscountApprovalService.cls` (Vertragsgate-Quelle, bulk-geladen pro Kontext über `RahmenvertragVolumeService.findCoveringContracts`), Close-Won-Gate-Meldung in `DiscountApprovalHandler` nennt agreed level + Gap. Bestehende 509-Tests bleiben unverändert grün (Regression).
5. **Warnungen**: `classes/RahmenvertragRiskBatch.cls` (Midpoint: `Start <= Today <= Ende`, `Today >= Mitte`, `Erreichtes < Schwelle * Zugesagt` mit Schwelle aus WarnConfig, default 40 %, Marker null), `classes/RahmenvertragErneuerungBatch.cls` (`Today >= Ende − Erneuerungserinnerung_Tage__c`, default 90d, `Today < Ende`, Marker null), `classes/RahmenvertragWarnScheduler.cls` (plant beide; `System.schedule` = Org-Step), `classes/RahmenvertragNotifier.cls` (Haus-Form 553: Empfänger dedupliziert, FeedItem + Mail, `sentInTest`-Naht).
5b. **WarnConfig (MDT, Spec v2)**: `objects/SCRUM562_WarnConfig__mdt/` (object-meta in Haus-428-Form: `CustomObject`, visibility Public; Felder `Gefaehrdung_Schwelle_Prozent__c`, `Erneuerungserinnerung_Tage__c`) + `customMetadata/SCRUM562_WarnConfig__mdt.Standard.md-meta.xml` (Default 40/90 — Record kommt mit dem Deploy). Naming folgt Haus-428 (`SCRUM428_CaseLimitConfig__mdt`); Developer darf an Repo-Konvention anpassen.
6. **Layouts** (nur Classic im Repo — Haus-Befund): `layouts/Rahmenvertrag__c-Rahmenvertrag (Sales) Layout.layout-meta.xml` (Kunde, Termine, Zusage, Fortschritt, aktueller Level/Rabatt, Gap, Gefährdung, Renewal-Felder, Related Lists Stufen/Ausnahmen/Historie) und `layouts/Rahmenvertrag__c-Rahmenvertrag (Service) Layout.layout-meta.xml` (nur Kunde, Termine, Name). **Layout-Zuweisung über die PS `layoutAssignments`** (kein Profil-Edit). Lightning-Record-Page = Org-Step (App Builder).
7. **Permission Sets**: `permissionsets/SCRUM562_Rahmenvertraege_Sales.permissionset-meta.xml` (Sales+Manager+PO: vollen CRUD auf Vertrag/Stufe/Ausnahme, read+create auf Historie, Layout-Zuweisung Sales; **jedes** neue nicht-required-Feld inkl. Lookups mit eigenem fieldPermissions-Eintrag — fls-gate-Regel) und `SCRUM562_Rahmenvertraege_Service.permissionset-meta.xml` (read auf Vertrag, keine kritischen Feldrechte, kein Zugriff auf Stufe/Ausnahme/Historie, Layout-Zuweisung Service). Beide PS werden in Test-Org (Developer) und Prod (DevOps) an `devops-agent` UND Meerwais Osmani zugewiesen + Read-back (`PermissionSetAssignment` + ein Feld über echte Session) — House-Handoff-Pflicht.
8. **Report** (Scope 9): `reportTypes/SCRUM562_Rahmenvertraege.reportType-meta.xml` (baseObject `Rahmenvertrag__c`, Haus-Shape 561; Spalten: `Name`, `Kunde__c.Name`, `Start_Datum__c`, `Ende_Datum__c`, `Zugesagtes_Volumen_EUR__c`, `Erreichtes_Volumen_EUR__c`, `Aktive_Stufe_Nr__c`, `Gueltiger_Rabatt_Prozent__c`, `Fehlbetrag_Bis_Naechste_Stufe_EUR__c`, `Ist_Gefaehrdet__c` — API-Namen, KEINE ListView-Tokens) + `reports/Sales/SCRUM562_Rahmenvertraege_Uebersicht.report-meta.xml` (`<scope>org</scope>`, Filter `Ende_Datum__c >= TODAY` (heute), Gruppierung nach `Kunde__c.Name` optional). Report-**Ordner**-Freigabe (wer darf öffnen) ist kein Source-Element → Org-Step.
9. **Testklassen** (PR-Gate, Haus-Form): `SCRUM562RahmenvertragVolumeTest` (Gruppenumfang, Ausschluss+Teilbaum, Korrektur bei Amount-/Stage-/CloseDate-Änderung und Löschung, Backfill, abgelaufene=frozen, Bulk), `SCRUM562RahmenvertragLevelTest` (Levelermittlung, Gap, Schwellen-Guard), `SCRUM562RahmenvertragGuardTest` (Lock, Renewal-Gate beide Zweige, Zyklus), `SCRUM562RahmenvertragHistorieTest` (Bedingungen+Stufen, Recalc-Rauschen-frei, CreatedBy-Attribution), `SCRUM562RahmenvertragWarnTest` (beide Batches, Marker, Manager-Auflösung+Fallback, `sentInTest`, Schwelle via Seam: 40 %-Grenzwertigkeit — 39 % warnt, 45 % warnt nicht — plus Fallback-Zweig ohne Config-Record), `SCRUM562DiscountGateTest` (509-Integration: Auto-Anlage, Close-Won-Block, Entscheidung+Begründung, Config-Fallback), `SCRUM562RahmenvertragFlsTest` (positiv Sales, **negativ Service** mit `isAccessible()==false`-Assertions auf kritischen Feldern unter runAs). E2E-Spec für Report-AC in `tests/e2e/` (Tester-Shape SCRUM-378).
   **Rework-Hinweis zu Stand `4e70c82` (Spec v2):** bereits gebaute Stellen, die 0.5 annehmen, umstellen — `RahmenvertragVolumeService.AT_RISK_FRACTION` (Zeile 26) und `computeRisk` (Zeile 391), `RahmenvertragRiskBatch` (Zeilen 7/42/59: Filter + Meldungstext), sowie die Asserts in Warn-/Volume-Tests, die 50 %-Verhalten unterlegen haben. Lesestelle = eine Config-Methode im Service; Test-Seam @TestVisible.

## Governor-Limits & Bulk (Mitigation)
- Trigger-Kontexte führen nur Validierung/Enqueue ohne eigene SOQL durch (521-Haus).
- Recalc: Dedup auf Konto-/Vertrags-Menge; ein Baum-`Account`-SOQL + eine Stufen-SOQL pro Job; pro Vertrag ein Aggregate-SOQL; keine SOQL in Konten-Schleifen. 40 Verträge sind die Obergrenze des Kandidatensatzes.
- Batches: QueryLocator, Chunk 50 (555-Haus), Marker-Gates gegen Mehrfachversand, Notifier dedupliziert Empfänger.
- Opportunity-Import (tausende Deals): ein Queueable pro Trigger-Kontext; Recalc-Jobs deduplizieren affected contracts.

## Technischer Abnahme-Check (ergänzt die PO-AC; jeder Punkt braucht benannten Test)
1. Won-Chance mit CloseDate im Term eines gedeckten Kunden erhöht `Erreichtes_Volumen_EUR__c` automatisch; Stornierung/Amount-Änderung/Stage-Weg-Wechsel korrigiert — `SCRUM562RahmenvertragVolumeTest`.
2. Konzernfall: Tochter-Won zählt bei Parent-Vertrag; ausgeschlossene Tochter (inkl. Teilbaum) zählt nicht — gleicher Test.
3. Backfill: Vertrag für laufenden Term → bereits gewonnene Deals zählen ab Start — gleicher Test.
4. Level: Erreichtes über Schwelle → `Aktive_Stufe_Nr__c`/`Gueltiger_Rabatt_Prozent__c`/`Fehlbetrag…` stimmen; bereits won-deals bleiben unverändert (kein Retro-Update) — `LevelTest` + Volume-Test.
5. Rabatt über Level → `Discount_Request__c`auto-Anlage, Close-Won `addError` bis Entscheidung, `Decision_By__c`+`Decision_Comment__c` gesetzt — `SCRUM562DiscountGateTest`.
6. Midpoint-Warnung (nur wenn `Erreichtes < 40 %` der Zusage — Wert aus WarnConfig; 45 % warnt nicht) und Erneuerungserinnerung (default 90 Tage) je genau einmal an Owner+Manager; Marker-Reset bei Erhöhung der Zusage — `SCRUM562RahmenvertragWarnTest`.
7. Renewal-Gate: Zusage verfehlt → Nachfolge/Ende-Erhöhung nur mit Entscheider+Begründung; erfüllt → ohne Pflichtfelder — `SCRUM562RahmenvertragGuardTest` (Identitätszweig je nach gemessenem Datenstand).
8. Nach `Ende_Datum__c`: kein Update auf Vertrag/Stufe/Ausnahme, kein Löschen des Vertrags — `SCRUM562RahmenvertragGuardTest`.
9. Historie: jede Bedingungs-/Stufen-Änderung mit Wer/Wann/alt/neu sichtbar; Recalc erzeugt keine Historiezeilen — `SCRUM562RahmenvertragHistorieTest`.
10. Report zeigt alle laufenden Verträge mit Zusage/Fortschritt/Level/Gefährdung; scope org — Report-Shape per Deploy-Validator + E2E/PO-Readback (Zählung: 40 Verträge nach Backfill-Eingabe — PO/Test zählt vor Abnahme; „0 Records" = unerfüllt).
11. FLS: Sales-User liest Beträge/Rabatt; Service-User sieht Vertrag (Kunde, Termine) aber kritische Felder sind `isAccessible()==false`; beide PS an beide Org-User zugewiesen + Read-back im Handoff-Kommentar — `SCRUM562RahmenvertragFlsTest` + Handoff-Evidenz.

## Org-Setup-Schritte (kein Apex-Test bar — Read-back als Evidenz)
| # | Schritt | Wer | Read-back |
|---|---|---|---|
| 1 | `System.schedule` für beide Batches (Test-Org) | Developer | `AsyncApexJob` nach erstem Fire (Haus 505: Job-Tabellen nicht querybar) |
| 2 | PS-Zuweisung an `devops-agent` + Meerwais Osmani (Test-Org) | Developer | `PermissionSetAssignment` + Feld-Readback |
| 3 | Lightning-Record-Page für `Rahmenvertrag__c` (App Builder) | Developer (Test-Org) / DevOps (Prod, Release) | Screenshot/Record-Ansicht |
| 4 | Report-Ordner-Freigabe „Sales" für Sales/Manager/PO | DevOps | Report öffnet für PO |
| 5 | `Discount_Approval_Config__c` existiert (509-Voraussetzung für vollen Request-Lifecycle) | Developer misst | SOQL Count ≥ 1 |
| 6 | Datenstand Manager-Auflösung (Mapping/`ManagerId`) messen → Renewal-Identitätszweig festlegen | Developer | Query-Ergebnis im Dev-Notizen-File |
| 7 | Prod am Release: `System.schedule`, PS-Zuweisungen (`devops-agent@cline.de` + Meerwais), Record-Page, Ordner-Freigabe | DevOps | je Read-back im Release-Kommentar |

## ⚠️ Befunde / Offene Punkte (blockieren die Implementierung NICHT)
**Erledigt (Nutzer-Antwort 24.12.):** Bestätigung 1 → Schwelle 40 %, config-abel (ADR-11 v2, WarnConfig-MDT); Bestätigung 2 → Approval mit Begründung über 509-Pfad (ADR-6). Beide Punkte sind damit keine offenen Fragen mehr.
- [ ] **Trade-off OWD**: Public Read Only heißt, Reps sehen alle Verträge (inkl. Beträge voneinander) — PO-Klassifizierung „nicht außerhalb Sales/Management" ist damit erfüllt; strengere Kunden-Segmentierung wäre ein Sharing-Projekt (Rollen-Zustand in Test-Org unverifiziert). → @po-agent/@user
- [ ] **Offer-Time-Visibility**: PO schließt neue Standard-Objektfelder aus → Sicht am Kunden (Account-Related-List + Sales-Layout mit aktuellem Rabatt/Gap); die Freigabe-Meldung bei Won nennt Level+Gap. Falls der User den Wert direkt auf der Chance will, wäre das ein Folgeticket (LWC/Feld). → @po-agent
- [ ] **Ausschluss-Semantik**: ausgeschlossene Tochter nimmt auch ihren Teilbaum raus (nicht explizit bestätigt, naheliegend). → @po-agent

Autoritative Build-Spec: dieses Dokument. Jira-Kommentar = Kurzform + Verweis.
