# SCRUM-546 Design — Field-History-Sichtbarkeit für Kreditlimit-Änderungen

**Ticket:** SCRUM-546 (Bug) · **Base:** origin/master `33de303` · **Branch:** `feature/SCRUM-546-field-history-ui`
**Entsprecher:** Architect-Agent · **Status:** Design freigegeben, wartet auf User-Entscheidung + User-Step (siehe Offene Punkte)

## Ziel
Finance sieht auf dem Account-Record in Lightning jede Änderung an `Credit_Limit__c` und `Outstanding_Balance__c` mit wer/wann/alt/neu — ohne FHT zu duplizieren und ohne Dauer-Drift.

## Ist-Zustand (eigene Messungen, Test-Org, 2026-12-20)
- **FHT funktioniert**: `AccountHistory` ist per SOQL querybar und enthält den Tester-Fixture-Eintrag (Credit_Limit__c 50000→75000, CreatedById=devops-agent, 2026-12-19T23:13:26Z). wer/wann/alt/neu sind vollständig vorhanden.
- Tester-Befund „Einträge auch über die API nicht lesbar" ist eine Fehlsonde: `FieldHistory`/`FieldHistoryArchive` sind die falschen Namen (FieldHistoryArchive = Big Object von Field Audit Trail). Richtig ist das `<Objekt>History`-Muster → `AccountHistory`.
- **Die Lücke ist rein UI-Seitig**: Die Field-History-Related-List wurde nie dem Layout hinzugefügt. Das Repo-Layout (`Account-Account Layout.layout-meta.xml`) enthält nur `RelatedActivityList`/`RelatedHistoryList` mit TASK.*-Feldern — Aktivitäts-Familie (sfdxtalk-Doku), nicht Field History; LEX rendert beide ohnehin nicht (Tester ariaSnapshot ×3: 6 von 8 Listen gerendert, Aktivitäts-Listen fehlen).
- **Metadata-Token unbekannt und nicht ratbar**: Die Plattform validiert `<relatedList>`-Tokens strikt (Control `ZzzControlList546` → „Cannot find related list"), 8 Kandidaten alle abgelehnt (Probe-Jobs `0AfWU00000e5Ais0AE` + 7 Einzeljobs, check-only, 0 Tests). Doku: `relatedList` ist Freitext, keine Enumerierung.

## Architektur-Entscheidungen (ADR)
1. **Gewählt — A: Org-Step (Classic-Layout-Editor) → Retrieve → Repo-Delta.**
   Der dokumentierte Plattform-Weg („Go to page layout and add field history related list" — Winter'21-Known-Issue; Konsens: Palette-Eintrag „<Objekt> History"). Der echte Token kommt ausschließlich aus dem Org-Retrieval, nie aus Ratespiel (Hausregel: kein unbewiesener Shape an den Developer). Nach dem Retrieval wird **nur der relatedLists-Eintrag** in die master-basierte Repo-Datei übernommen (nie ein komplettes org-retrieved Layout committen — Haus 468/469). Damit repo-managed → Prod reproduziert den Eintrag über den normalen Release-Deploy, zweiter Org-Step entfällt, kein Dauer-Drift.
2. **Fallback — B: eigenes Log-Objekt (531-Muster), nur zu aktivieren wenn das Retrieval den Eintrag nicht zeigt** (kein Metadata-Round-Trip). Dann: `Credit_History__c` mit **MasterDetail**-`Account__c` (Haus 468: Lookup rendert auf Standard-Objekten nur die Überschrift, 0 Zeilen; MasterDetail rendert — Beleg `OpenOpportunityHistory__c` „Offener Chancen-Verlauf" live), Trigger-Write via `SYSTEM_MODE` (Haus 506/509: in Trigger-Kontext erlaubt, User-FLS-unabhängig), Finance-Read per PS, Layout-Eintrag `<Objekt>.<Feld>`. Kosten: dupliciert FHT, MasterDetail-Propagation 15–30 min (Drittquelle), Bug-Size-Sprengung. **User-/PO-Entscheidung nötig.**
3. **Verworfen — C: Layout-Delta mit geratenem Token.** 8 Ablehnungen gemessen; unbewiesener Shape verboten.
4. **Verworfen — D: App-Builder/FlexiPage.** Haus 459/460: FlexiPage ersetzt das Legacy-Layout (Account hat eines); `objects/*/flexiPages/`-Dateien sind deploy-strukturell defekt (TypeInferenceError — blockiert gerade PR #291); Org-only ohne Repo-Delta ist exakt das Drift-Muster, für das das Prod-Drift-Gate existiert (AGENTS.md: drei gebrochene Prod-Releases).
5. **FHT bleibt aktiv** — `AccountHistory` bleibt API-Ablage (E2E-/CLI-Readback-Pfad); keine destruktive Änderung an 545-Artefakten. **Retention:** Die Plattform löscht FHT-Daten nach ~18 Monaten automatisch (kein User-Schalter; SE-/Doku-Konsens). Für dieses Geschäftsziel akzeptabel; längere Audit-Retention wäre ein Fall für Fallback B.

## Umsetzung — Schritte und Reihenfolge (wichtig!)
1. **USER-STEP (einmalig, Test-Org):** Setup → Page Layouts → **Account Layout** (dasselbe Layout, das SCRUM-545 angefasst hat) → Related-Lists-Palette → „Account History" hinzufügen → speichern.
2. **Developer:** `sf project retrieve start --metadata "Layout:Account-Account Layout" -o Test-Org` → den History-Eintrag extrahieren → **nur diesen Eintrag** in die master-basierte Repo-Datei `force-app/main/default/layouts/Account-Account Layout.layout-meta.xml` einfügen (Position: zwischen den bestehenden `<relatedLists>`-Blöcken). Wenn das Retrieval hängt: Gap benennen, nicht in Retry-Schleife (Haus 468/469).
3. **Kein Test-Org-Layout-Deploy aus diesem Ticket!** Die Org hat den Eintrag nach dem User-Step bereits; die Repo-Datei (master-Basis) enthält NICHT die +2 Feld-Items aus PR #291 (545, noch nicht gemerged) — ein Deploy würde sie aus der Org werfen. Repo-Delta ist Source-of-Truth für den Release-Deploy nach Merge von 545 UND 546.
4. **Merge-Reihenfolge:** 545 und 546 touchen dieselbe Layout-Datei (verschiedene Bereiche: Feld-Items vs. relatedLists-Eintrag) — nach Merge von 545 den 546-Branch auf main rebasen/mergen, damit beide Deltas in einer Datei stehen.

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
- [ ] **BLOCKIEREND — User:** Mechanismus A freigeben + User-Step 1 in Test-Org ausführen (oder Fallback B anweisen — dann Entscheidung B).
- [ ] Retention ~18 Monate akzeptabel? (PO — blockiert nicht)
- [ ] Die drei weiteren Account-Layouts (Marketing/Sales/Support): History auch dort? Default-Layout reicht für Konsistenz mit 545. (PO — blockiert nicht)

**Autoritative Notizen mit Messprotokoll:** `docs/SCRUM-546-notizen.md` (dieselbe Branch).
