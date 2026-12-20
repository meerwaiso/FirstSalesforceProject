# SCRUM-546 Tester-Notizen — Retest AC6-Fix (Field-History-Liste im Account-Layout)

Stand: 2026-12-20, Tester-Agent. Worktree `wt-546` (Sibling), **detached at `e63e82a`** = origin/feature/SCRUM-546-field-history-ui.
Der Branch ist im Architect-Worktree checked out → Commits hier per `git push origin HEAD:feature/SCRUM-546-field-history-ui` (Hausregel: Test-Dateien auf den fremden Branch, kein eigener PR).

## Auftrag (Jira 24863 + docs/SCRUM-546-design.md §Test-Plan)
- T1 (E2E): Fixture-Account, `Credit_Limit__c` zweifach ändern → Lightning-Record-Page → Related-Tab → Field-History-Liste („Account History“/„Field History“) zeigt Einträge (ariaSnapshot).
- T2 (Readback): `AccountHistory`-SOQL, Zeilenzahl == Änderungszahl.
- T3 (Repo/Drift): Layout-Block im Branch an Soll-Position; Org==Repo; PR #292 CI auf Head e63e82a.
- **KEINE Apex-Asserts gegen FHT im Test-Kontext** (FHT-Recording in @isTest unverifiziert) — Beweis-Artefakte = E2E + CLI-Readback.
- Org hat den Eintrag bereits (User-Step) — der Test prüft die Implementierung gegen den Org-Zustand, nicht gegen einen Deploy.

## Befunde
- [T3-Repo ✓] Block Zeilen 644–646: `<relatedLists><relatedList>RelatedEntityHistoryList</relatedList></relatedLists>` — nach `</relatedLists>` des RelatedPartnerList-Blocks (Zeile 643), ohne `<fields>`. Entspricht Handoff 24859 (Token aus Org-Retrieval, nie geraten).
- [T2 ✓] AccountHistory-Readback: totalSize=2, genau die zwei Änderungen `None→50000` und `50000→75000`, je mit CreatedDate (2026-12-20T12:28:06Z) + CreatedById (005WU000017tEKLYA2). Zeilenzahl == Änderungszahl.
- [T1 ✓] Heading „Account History (3)" im Related-Tab (vor dem Fix: keine solche Liste — Bug-Befund stand). Zeilen: `20.12.2026, 13:28 Kreditlimit devops-agent 50.000 €` und `… 50.000 € 75.000 €` (alt/neu), plus eine „Created."-Zeile. **Wording-Frust: das Feld heißt in der Liste „Kreditlimit" (Label), NICHT „Credit_Limit__c".**
- [T1-Trap] Default-Viewport: Heading da, Zeilen NICHT gerendert (Virtualization). `scrollIntoViewIfNeeded` auf den Heading mounted die Liste wieder weg (Zeile verschwindet aus dem Snapshot). **Lösung: Viewport 1280×2400, NICHT scrollen** — dann rendern alle Zeilen.
- [Locator] Heading-Text ist „Account History (3)" (Zähler-Suffix) — exakter Match auf „Account History" schlägt fehl; regex /Account History/ verwenden.