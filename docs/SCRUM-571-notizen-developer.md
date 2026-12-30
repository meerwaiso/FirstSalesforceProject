# SCRUM-571 Notizen (Developer)

## Erledigt (2026-12-30)
- Phase 1 Deployed: 3 Felder (Account.Bestellnummer_Pflicht__c, Opportunity.Bestellnummer_Kunde__c, Opportunity.Bestellnummer_Status__c). Deploy-ID s. Ticket.
- Phase 2 Deployed: VR Bestellnummer_PflichtBeiWon, PS SCRUM571_Bestellnummer, 5 Layout-Deltas, Report Sales/Chancen_Bestellnummer_Fehlt. Deploy 0AfWU00000eMeML0A0 Succeeded.
- Phase 3 Deployed: SCRUM571BestellnummerTest + SCRUM571BestellnummerFlsTest. Deploy 0AfWU00000eMez30AC Succeeded.
- O-1 BEANTWORTET: Cross-Object-Referenz `Account.Bestellnummer_Pflicht__c` in der VR-Formel wird von Test-Org akzeptiert (Dry-run + Real-Deploy grün). Kein Fallback nötig.

## Harte Befunde
- **SOQL hat KEIN ISBLANK()** — `WHERE ISBLANK(Feld)` wirft "unexpected token" bei Compile UND in `sf data query`. Fix: `Feld = null` (gemessen mit Probe-Klassen + Tooling). ISBLANK existiert nur in Formeln.
- **VR errorMessage max 255 Zeichen** (Deploy-Gate, wie schon description).
- **`sf sobject describe` zeigt frisch deployte CustomFields nicht** (Cache/FLS) — FieldDefinition via `sf data query -t` ist die verlässliche Quelle. `No such column` im User-SOQL = FLS (User hat PS noch nicht), nicht fehlendes Feld.
- **Deploy-IDs exakt tippen**: `sf project deploy report -i <id>` — falsche ID gibt leeren Output, nicht Fehler.
- Probe-Klassen für Compile-Checks brauchen `.cls-meta.xml` nebenbei (`-d /tmp/X.cls` verlangt X.cls-meta.xml) und exakt gleichen Namen wie die Klasse (File-name-mismatch).
- Test-Org Usern für PS-Zuweisung: devops-agent = 005WU000017tEKLYA2, Meerwais Osmani = 005WU000017tBhRYAU.
- Stage-Wert `Closed Won` (Architekt B1) bestätigt durch erfolgreiche Test-Runs.

## Offene Schritte (dieses Ticket)
- [x] Tests grün: Run 707WU00001drCh5 — 7/7 Passed (Outcome: Passed)
- [x] PS zugewiesen an devops-agent (005WU000017tEKLYA2) + Meerwais Osmani (005WU000017tBhRYAU), Read-back 2 Zeilen
- [x] OS-4: Account mit Flag=true angelegt, per `sf data get record` gelesen (Bestellnummer_Pflicht__c = True), wieder gelöscht
- [x] Agent_Field_Access: scripts/agent-field-access.py gelaufen (3 Felder), committed + deployed (0AfWU00000eMf3t0AC) — Pre-push-Hook verlangt das
- [x] Test-Fixes: Fixture-User braucht SCRUM459_FollowupMonitoring_Read/Write (OpportunityFollowupMonitorTrigger läuft im USER-Modus, Haus SCRUM-445); AC2: Text-Formula "" liest als null zurück
- [ ] OS-1 Lightning-Placement: OFFENER SETUP-UI-SCHRITT — Belege: Opportunity_Record_Page (Org, unmanaged, nicht im Repo) nutzt force:detailPanel OHNE explizite Feldkonfiguration; Haus-460/504: deployte RecordPage aktiviert sich nicht + Feld-FlexiPages treffen Deploy-Engine-Limit ("Feld-frei", Matrix 411 #18389); SCRUM-555 D1 wurde per User-Klick im Chat gelöst. Account-Seite: kein Account-RecordPage in der Org (471-Befund) → rendert aus Classic-Layout = Deployed. → User-Klick (App Builder) bzw. Tester verifiziert beide UIs.
- [x] PR + Handoff an Architect

## SCRUM-572 (Bug AC5-Report, 2026-12-30)
- Ursache gemessen (Tester + Org-Retrieve): Org hatte dem Report automatisch `timeFrameFilter INTERVAL_CURRENT` auf CLOSE_DATE verpasst (Runner-Default „Current FQ“). Memory-Regel bestätigt: bei EXISTING Reports entfernt das Weglassen den alten Filter NICHT — explizit setzen nötig.
- Fix: expliziter `timeFrameFilter` INTERVAL_CUSTOM 2000-01-01..2099-12-31 auf CLOSE_DATE (Haus-Muster `Chancen_Ohne_Decision_Maker`); showGrandTotal/showSubTotals von der Org-Retrieve übernommen.
- Design-Abweichung dokumentiert: Design §4 sagte „kein timeFrameFilter“ — die Org hat genau das stattdessen kaputt gemacht; der Fix stellt die Design-Intention („alles zeigen“) her. Architect kann im Review widersprechen.
- Deploy 0AfWU00000eMimX0AS Succeeded; Org-Read-back: timeFrameFilter = INTERVAL_CUSTOM 2000-2099 ✓.
- Tester-Fixtures waren weg (0 Zeilen) → `sf apex run --file tests/e2e/scr571-e2e-seed.apex` idempotent neu gelaufen; 3 Chancen vorhanden (A ohneNummer 2027-01-29, B mitNummer, C keinFlag).
- Leer-Wert-Filter (`equals` + leer) funktioniert laut Tester korrekt — Verdacht aus Kommentar 25175 widerlegt.

## `sf data create record` Syntax (gemessen, CLI 2.150.6)
`-v/--values` nimmt EINEN String `Feld=wert Feld2=wert2` (space-separierte Paare), kein JSON, kein wiederholtes -v.

