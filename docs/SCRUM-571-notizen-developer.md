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
- [ ] Tests grün? (Run: proc_8ca9d564a7ad)
- [ ] PS zuweisen an beide User + Read-back PermissionSetAssignment
- [ ] OS-4: Feld durch echte Session lesen
- [ ] PR + Handoff an Architect
