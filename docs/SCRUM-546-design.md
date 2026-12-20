# SCRUM-546 Design — Field-History-Sichtbarkeit für Kreditlimit-Änderungen

**Ticket:** SCRUM-546 (Bug) · **Base:** origin/master `33de303` · **Branch:** `feature/SCRUM-546-field-history-ui`
**Verfasser:** Architect-Agent · **Status:** Design bestätigt (2026-12-20): Mechanik A tragfähig (LEX-Render bestätigt), Token-Exploration erschöpft — **wartet nur noch auf User-Step 1** (siehe Offene Punkte)

## Ziel
Finance sieht auf dem Account-Record in Lightning jede Änderung an `Credit_Limit__c` und `Outstanding_Balance__c` mit wer/wann/alt/neu — ohne FHT zu duplizieren und ohne Dauer-Drift.

## Ist-Zustand (eigene Messungen, Test-Org, 2026-12-20)
- **FHT funktioniert**: `AccountHistory` ist per SOQL querybar und enthält den Tester-Fixture-Eintrag (Credit_Limit__c 50000→75000, CreatedById=devops-agent, 2026-12-19T23:13:26Z). wer/wann/alt/neu sind vollständig vorhanden.
- Tester-Befund „Einträge auch über die API nicht lesbar" ist eine Fehlsonde: `FieldHistory`/`FieldHistoryArchive` sind die falschen Namen (FieldHistoryArchive = Big Object von Field Audit Trail). Richtig ist das `<Objekt>History`-Muster → `AccountHistory`.
- **Die Lücke ist rein UI-Seitig**: Die Field-History-Related-List wurde nie dem Layout hinzugefügt. Das Repo-Layout (`Account-Account Layout.layout-meta.xml`) enthält nur `RelatedActivityList`/`RelatedHistoryList` mit TASK.*-Feldern — Aktivitäts-Familie (sfdxtalk-Doku; SE warnt exakt vor dieser Verwechslung), nicht Field History; LEX rendert die Aktivitäts-Listen ohnehin nicht (Tester ariaSnapshot ×3: 6 von 8 Listen gerendert).
- **Metadata-Token unbekannt und nicht ratbar — Exploration erschöpft (3 Runden, 13 Kandidaten + 1 Kontrolle, alle abgelehnt)**: Die Plattform validiert `<relatedList>`-Tokens strikt (Control `ZzzControlList546` → „Cannot find related list"). Zwei Befunde aus den Ablehnungen: (1) `<ChildSObject>.<Field>` (z. B. `AccountHistory.AccountId`) ist **nur Custom-Object-Listen vorbehalten** („no CustomField named … found"); (2) der Describe-Relationship-Name (`Histories` für AccountHistory) ist **nicht** der Layout-Token (abgelehnt). Auch das Palette-Label selbst („Account History", mit Leerzeichen) wurde abgelehnt. Doku: `relatedList` ist Freitext, keine Enumerierung; gh-Search/Registry/Doku ergaben keinen Treffer. → Der Token kommt ausschließlich aus dem Org-Retrieval nach dem Step.
- **Retrieve-Diff-Beweis (2026-12-20)**: Org-Layout (`sf project retrieve … --output-dir retr546`) vs. master = 3 Hunks: customButtons-Umstellung (kosmetisch), **+2 Feld-Items aus 545** (`Credit_Limit__c`, `Outstanding_Balance__c` — deployed, PR #291 noch nicht gemerged), **KEINE relatedLists-Änderung** → **User-Step (noch) nicht performed**; Org-Stand = master + 545-Delta.
- **LEX-Render bestätigt** (4 Quellen, Notizen Messung 11): Die Field-History-List (Palette-Eintrag „\<Objekt\> History" bzw. „\<Objekt\> Field History" — Wortlaut variiert je nach Org-Version) rendert auf der Lightning-Record-Page, sobald sie dem Layout hinzugefügt wurde. Die Mechanik ist tragfähig; es fehlt ausschließlich der Step.

## Architektur-Entscheidungen (ADR)
1. **Gewählt — A: Org-Step (Classic-Layout-Editor) → Retrieve → Repo-Delta.**
   Der dokumentierte Plattform-Weg („Go to page layout and add field history related list" — Winter'21-Known-Issue; Konsens: Palette-Eintrag „\<Objekt\> History"). Der echte Token kommt ausschließlich aus dem Org-Retrieval, nie aus Ratespiel (Hausregel: kein unbewiesener Shape an den Developer; 13 Ablehnungen gemessen). Nach dem Retrieval wird **nur der relatedLists-Eintrag** in die master-basierte Repo-Datei übernommen (nie ein komplettes org-retrieved Layout committen — Haus 468/469). Damit repo-managed → Prod reproduziert den Eintrag über den normalen Release-Deploy, zweiter Org-Step entfällt, kein Dauer-Drift. LEX-Render: bestätigt (Ist-Zustand).
2. **Fallback — B: eigenes Log-Objekt (531-Muster), nur zu aktivieren wenn der User den Org-Step ausdrücklich nicht ausführt** (kein Metadata-Round-Trip). Dann: `Credit_History__c` mit **MasterDetail**-`Account__c` (Haus 468: Lookup rendert auf Standard-Objekten nur die Überschrift, 0 Zeilen; MasterDetail rendert — Beleg `OpenOpportunityHistory__c` „Offener Chancen-Verlauf" live), Trigger-Write via `SYSTEM_MODE` (Haus 506/509: in Trigger-Kontext erlaubt, User-FLS-unabhängig), Finance-Read per PS, Layout-Eintrag `<Objekt>.<Feld>`. Kosten: dupliciert FHT, MasterDetail-Propagation 15–30 min (Drittquelle), Bug-Size-Sprengung. **User-/PO-Entscheidung nötig.**
3. **Verworfen — C: Layout-Delta mit geratenem Token.** 13 Ablehnungen in 3 Runden gemessen; unbewiesener Shape verboten.
4. **Verworfen — D: App-Builder/FlexiPage.** Haus 459/460: FlexiPage ersetzt das Legacy-Layout (Account hat eines); `objects/*/flexiPages/`-Dateien sind deploy-strukturell defekt (TypeInferenceError — blockiert gerade PR #291); Org-only ohne Repo-Delta ist exakt das Drift-Muster, für das das Prod-Drift-Gate existiert (AGENTS.md: drei gebrochene Prod-Releases).
5. **FHT bleibt aktiv** — `AccountHistory` bleibt API-Ablage (E2E-/CLI-Readback-Pfad); keine destruktive Änderung an 545-Artefakten. **Retention:** Die Plattform löscht FHT-Daten nach ~18 Monaten automatisch (kein User-Schalter; SE-/Doku-Konsens). Für dieses Geschäftsziel akzeptabel; längere Audit-Retention wäre ein Fall für Fallback B.

## Umsetzung — Schritte und Reihenfolge (wichtig!)
1. **USER-STEP (einmalig, Test-Org):** Setup (Zahnrad) → Object Manager → Account → Page Layouts → **„Account Layout"** (das Default-Layout — erkennbar an den beiden Credit-Feld-Items aus 545) → im Palette-Bereich „Related Lists" den Eintrag **„Account History"** (Wortlaut je nach Version auch „Account Field History") auf das Layout ziehen (unter die bestehenden Listen) → **Save**. **Nicht „Related History List"** — das ist die Aktivitäts-/TASK-Liste (exakt die Verwechslung, vor der die SE warnt).
2. **Architect (nach „erledigt", Minuten):** `sf project retrieve start --metadata "Layout:Account-Account Layout" -o Test-Org --output-dir retr546` (output-dir **nicht** `force-app` — RetrieveTargetDirOverlapsError) → Diff vs. master → exakten `<relatedLists>`-Block (Token + Felder) extrahieren → **Block wörtlich im Jira-Kommentar bereitstellen**. Wenn das Retrieval hängt: Gap benennen, nicht in Retry-Schleife (Haus 468/469).
3. **Developer:** Block 1:1 in `force-app/main/default/layouts/Account-Account Layout.layout-meta.xml` (master-Basis, relatedLists-Sektion) anwenden → Branch von master, PR, CI. **Kein Test-Org-Layout-Deploy aus diesem Ticket!** Die Org hat den Eintrag nach dem Step bereits; die master-basierte Datei enthält NICHT die +2 Feld-Items aus PR #291 — ein Deploy würde sie aus der Org werfen. Repo-Delta ist Source-of-Truth für den Release-Deploy nach Merge von 545 UND 546.
4. **Merge-Reihenfolge:** 545 und 546 touchen dieselbe Layout-Datei (verschiedene Bereiche: Feld-Items vs. relatedLists-Eintrag — git-merge wahrscheinlich konfliktfrei) — nach Merge von 545 den 546-Branch auf main rebasen/mergen. 545-Merge ist blockiert vom FlexiPage-Defekt-Entscheid (User) — unabhängig von 546.

## Test-Plan (für Tester)
- **T1 (E2E, das Artefakt dieser Bug-Klasse):** Fixture-Account anlegen, `Credit_Limit__c` als Finance-User zweifach ändern → Lightning-Record-Page → Field-History-Related-List zeigt Einträge mit Feld/Alt/Neu/erstellt von/erstellt am (ariaSnapshot — Browser-Snapshot war der Nachweis, der den Bug gefunden hat).
- **T2 (Readback):** `sf data query -q "SELECT Field, OldValue, NewValue, CreatedDate, CreatedById FROM AccountHistory WHERE Field='Credit_Limit__c' AND AccountId=:fixture"` — Zeilenzahl == Änderungszahl (querybar, Messung oben).
- **T3 (Repo/Drift):** Layout-Delta im Branch, Org==Repo nach Deploy-Stand; Prod-Drift-Gate läuft wie üblich.
- Hinweis: Apex-Asserts gegen `AccountHistory` im Test-Kontext sind unverifiziert (FHT-Recording in @isTest nicht gemessen) — E2E + CLI-Readback sind die Beweis-Artefakte; kein Apex-Test verlangen, dessen Verhalten in Test-Kontext unbelegt ist.

## ⚠️ Befunde
- Die `RelatedHistoryList`/`RelatedActivityList`-Einträge mit TASK.*-Feldern im Repo-Layout sind Aktivitäts-Familien-Artefakte — **nicht** im Rahmen dieses Tickets „reparieren" (sie rendern in LEX ohnehin nicht; Änderung = fremder Scope).
- PR #291 (545) bleibt Gate-rot wegen des vorbestehenden FlexiPages-Defekts (User-Entscheidung offen) — unabhängig von 546.
- Sales-Sichtbarkeit: `SCRUM545_Sales_Credit_Read` gibt Read auf beide Felder → Sales sieht die History-Einträge dieser Felder (konsistent zur 545-FLS-Haltung). History NUR für Finance = Scope-Änderung (PO-Entscheidung, offener Punkt).

## Offene Punkte
- [ ] **BLOCKIEREND — User:** Step 1 in Test-Org ausführen (Klick-Anleitung im Jira-Kommentar 2026-12-20 + DM). Alternative ohne Klick: Fallback B anweisen (dann Entscheidung B).
- [ ] Retention ~18 Monate akzeptabel? (PO — blockiert nicht)
- [ ] Die drei weiteren Account-Layouts (Marketing/Sales/Support): History auch dort? Default-Layout reicht für Konsistenz mit 545. (PO — blockiert nicht)

**Autoritative Notizen mit Messprotokoll:** `docs/SCRUM-546-notizen.md` (dieselbe Branch).