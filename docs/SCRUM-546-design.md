# SCRUM-546 Design — Field-History-Sichtbarkeit für Kreditlimit-Änderungen

**Ticket:** SCRUM-546 (Bug) · **Base:** origin/master `33de303` · **Branch:** `feature/SCRUM-546-field-history-ui`
**Verfasser:** Architect-Agent · **Status:** **Umsetzung übergeben an Developer-Agent (2026-12-20):** User-Step performed, Token `RelatedEntityHistoryList` ermittelt, Deploy-Shape check-only validiert (Job `0AfWU00000e5Jvp0AE`, Succeeded).

## Ziel
Finance sieht auf dem Account-Record in Lightning jede Änderung an `Credit_Limit__c` und `Outstanding_Balance__c` mit wer/wann/alt/neu — ohne FHT zu duplizieren und ohne Dauer-Drift.

## Ist-Zustand (eigene Messungen, Test-Org, 2026-12-20)
- **FHT funktioniert**: `AccountHistory` ist per SOQL querybar und enthält den Tester-Fixture-Eintrag (Credit_Limit__c 50000→75000, CreatedById=devops-agent, 2026-12-19T23:13:26Z). wer/wann/alt/neu sind vollständig vorhanden.
- Tester-Befund „Einträge auch über die API nicht lesbar" ist eine Fehlsonde: `FieldHistory`/`FieldHistoryArchive` sind die falschen Namen (FieldHistoryArchive = Big Object von Field Audit Trail). Richtig ist das `<Objekt>History`-Muster → `AccountHistory`.
- **Die Lücke war rein UI-Seitig**: Die Field-History-Related-List fehlte im Layout. Das Repo-Layout (`Account-Account Layout.layout-meta.xml`) enthält nur `RelatedActivityList`/`RelatedHistoryList` mit TASK.*-Feldern — Aktivitäts-Familie (sfdxtalk-Doku; SE warnt exakt vor dieser Verwechslung), nicht Field History; LEX rendert die Aktivitäts-Listen ohnehin nicht (Tester ariaSnapshot ×3: 6 von 8 Listen gerendert).
- **Metadata-Token nicht ratbar — Exploration erschöpft (3 Runden, 13 Kandidaten + 1 Kontrolle, alle abgelehnt)**: Die Plattform validiert `<relatedList>`-Tokens strikt (Control `ZzzControlList546` → „Cannot find related list"). Zwei Befunde aus den Ablehnungen: (1) `<ChildSObject>.<Field>` (z. B. `AccountHistory.AccountId`) ist **nur Custom-Object-Listen vorbehalten** („no CustomField named … found"); (2) der Describe-Relationship-Name (`Histories` für AccountHistory) ist **nicht** der Layout-Token. Auch das Palette-Label selbst („Account History", mit Leerzeichen) wurde abgelehnt. **ERLEDIGT 2026-12-20:** Der echte Token kam ausschließlich aus dem Org-Retrieval nach dem User-Step: **`RelatedEntityHistoryList`** (Block ohne `<fields>`, wörtlich in Notizen Messung 12) — die 13 Ablehnungen bestätigten, dass er nicht ratbar war.
- **Retrieve-Diff-Beweis**: VOR dem Step (retr546): Org-Layout vs. master = customButtons-Umstellung (kosmetisch) + 2 Feld-Items aus 545 (`Credit_Limit__c`, `Outstanding_Balance__c` — deployed, PR #291 noch nicht gemerged), keine relatedLists-Änderung. NACH dem Step (retr546b): +1 Hunk = der History-Block (Notizen Messung 12/13).
- **LEX-Render bestätigt** (4 Quellen, Notizen Messung 11): Die Field-History-List rendert auf der Lightning-Record-Page, sobald sie dem Layout hinzugefügt wurde.

## Architektur-Entscheidungen (ADR)
1. **Gewählt — A: Org-Step (Classic-Layout-Editor) → Retrieve → Repo-Delta.** ✅ Token ermittelt + Shape validiert.
   Der dokumentierte Plattform-Weg („Go to page layout and add field history related list" — Winter'21-Known-Issue; Konsens: Palette-Eintrag „\<Objekt\> History"). Der echte Token kam ausschließlich aus dem Org-Retrieval, nie aus Ratespiel (Hausregel: kein unbewiesener Shape an den Developer; 13 Ablehnungen gemessen). **Token: `RelatedEntityHistoryList`**; Shape (master-Datei + Block) check-only gegen Test-Org validiert — Succeeded, Job `0AfWU00000e5Jvp0AE`. In die Repo-Datei wird **nur der relatedLists-Block** übernommen (nie ein komplettes org-retrieved Layout committen — Haus 468/469). Damit repo-managed → Prod reproduziert den Eintrag über den normalen Release-Deploy, zweiter Org-Step entfällt, kein Dauer-Drift.
2. **Fallback — B: eigenes Log-Objekt (531-Muster)** — NICHT aktiviert (User-Step performed, A tragfähig). Nur für die Akte: `Credit_History__c` mit MasterDetail-`Account__c` (Haus 468: Lookup rendert 0 Zeilen; MD rendert — Beleg `OpenOpportunityHistory__c` live; Trigger-Write via SYSTEM_MODE, Haus 506/509), Kosten: dupliciert FHT, MasterDetail-Propagation 15–30 min, Bug-Size-Sprengung.
3. **Verworfen — C: Layout-Delta mit geratenem Token.** 13 Ablehnungen in 3 Runden gemessen; `RelatedEntityHistoryList` war unter keinem Kandidaten — Ratespiel hätte gescheitert.
4. **Verworfen — D: App-Builder/FlexiPage.** Haus 459/460: FlexiPage ersetzt das Legacy-Layout (Account hat eines); `objects/*/flexiPages/`-Dateien sind deploy-strukturell defekt (TypeInferenceError — blockiert gerade PR #291); Org-only ohne Repo-Delta ist exakt das Drift-Muster, für das das Prod-Drift-Gate existiert (AGENTS.md: drei gebrochene Prod-Releases).
5. **FHT bleibt aktiv** — `AccountHistory` bleibt API-Ablage (E2E-/CLI-Readback-Pfad); keine destruktive Änderung an 545-Artefakten. **Retention:** Die Plattform löscht FHT-Daten nach ~18 Monaten automatisch (kein User-Schalter; SE-/Doku-Konsens). Für dieses Geschäftsziel akzeptabel; längere Audit-Retention wäre ein Fall für Fallback B.

## Umsetzung — Schritte und Reihenfolge
1. ~~**USER-STEP (einmalig, Test-Org):** Setup → Object Manager → Account → Page Layouts → „Account Layout" → Related-Lists-Palette → „Account History" hinzufügen → speichern.~~ ✅ **erledigt (User, 2026-12-20)** — Retrieval bestätigt den Eintrag.
2. ~~**Architect: Retrieval → Diff → Block extrahieren.**~~ ✅ **erledigt (2026-12-20):**
   ```xml
   <relatedLists>
       <relatedList>RelatedEntityHistoryList</relatedList>
   </relatedLists>
   ```
   Position: **nach** dem `</relatedLists>` des `RelatedPartnerList`-Blocks (master-Zeile 643), **vor** `<relatedObjects>ParentId</relatedObjects>` (master-Zeile 644). Kein `<fields>`-Element (Plattform-Default — so im Org-Retrieval). Shape check-only validiert: master-Datei + Block → Deploy-Validate gegen Test-Org **Succeeded** (Job `0AfWU00000e5Jvp0AE`, RunRelevantTests, keine Volle Suite).
3. **Developer-Agent:** Block 1:1 in `force-app/main/default/layouts/Account-Account Layout.layout-meta.xml` einfügen (master-basierte Repo-Datei, relatedLists-Sektion, Position wie oben) → auf dem **bestehenden Branch** `feature/SCRUM-546-field-history-ui` arbeiten (Basis `33de303` = aktueller master, Docs bereits darauf), PR base master, CI abwarten. **Kein Test-Org-Layout-Deploy aus diesem Ticket!** Die Org hat den Eintrag nach dem Step bereits; die master-basierte Datei enthält NICHT die +2 Feld-Items aus PR #291 — ein Deploy würde sie aus der Org werfen. Repo-Delta ist Source-of-Truth für den Release-Deploy nach Merge von 545 UND 546.
4. **Merge-Reihenfolge:** 545 und 546 touchen dieselbe Layout-Datei (verschiedene Bereiche: Feld-Items vs. relatedLists-Eintrag — git-merge wahrscheinlich konfliktfrei) — nach Merge von 545 den 546-Branch auf main rebasen/mergen. 545-Merge ist blockiert vom FlexiPage-Defekt-Entscheid (User) — unabhängig von 546.

## Test-Plan (für Tester)
- **T1 (E2E, das Artefakt dieser Bug-Klasse):** Fixture-Account anlegen, `Credit_Limit__c` als Finance-User zweifach ändern → Lightning-Record-Page → Field-History-Related-List („Account History"/„Field History" im Related-Tab) zeigt Einträge mit Feld/Alt/Neu/erstellt von/erstellt am (ariaSnapshot — Browser-Snapshot war der Nachweis, der den Bug gefunden hat).
- **T2 (Readback):** `sf data query -q "SELECT Field, OldValue, NewValue, CreatedDate, CreatedById FROM AccountHistory WHERE Field='Credit_Limit__c' AND AccountId=:fixture"` — Zeilenzahl == Änderungszahl (querybar, Messung oben).
- **T3 (Repo/Drift):** Layout-Delta im Branch, Org==Repo nach Deploy-Stand; Prod-Drift-Gate läuft wie üblich.
- Hinweis: Apex-Asserts gegen `AccountHistory` im Test-Kontext sind unverifiziert (FHT-Recording in @isTest nicht gemessen) — E2E + CLI-Readback sind die Beweis-Artefakte; kein Apex-Test verlangen, dessen Verhalten in Test-Kontext unbelegt ist.

## ⚠️ Befunde
- Die `RelatedHistoryList`/`RelatedActivityList`-Einträge mit TASK.*-Feldern im Repo-Layout sind Aktivitäts-Familien-Artefakte — **nicht** im Rahmen dieses Tickets „reparieren" (sie rendern in LEX ohnehin nicht; Änderung = fremder Scope).
- PR #291 (545) bleibt Gate-rot wegen des vorbestehenden FlexiPages-Defekts (User-Entscheidung offen) — unabhängig von 546.
- Sales-Sichtbarkeit: `SCRUM545_Sales_Credit_Read` gibt Read auf beide Felder → Sales sieht die History-Einträge dieser Felder (konsistent zur 545-FLS-Haltung). History NUR für Finance = Scope-Änderung (PO-Entscheidung, offener Punkt).

## Offene Punkte
- [x] ~~BLOCKIEREND — User-Step~~ **ERLEDIGT 2026-12-20** (Token `RelatedEntityHistoryList` geliefert, Shape validiert).
- [ ] Retention ~18 Monate akzeptabel? (PO — blockiert nicht)
- [ ] Die drei weiteren Account-Layouts (Marketing/Sales/Support): History auch dort? Default-Layout reicht für Konsistenz mit 545. (PO — blockiert nicht)

**Autoritative Notizen mit Messprotokoll:** `docs/SCRUM-546-notizen.md` (dieselbe Branch).