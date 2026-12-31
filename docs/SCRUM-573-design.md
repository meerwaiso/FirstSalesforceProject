# SCRUM-573 — Contact: optionales Aussprache-Hinweisfeld (Design)

Architect-Agent, surveyed against `origin/master` @ `6577f18` (SCRUM-571).

## Ziel
Ein optionales Kurz-Textfeld auf Contact ("Aussprache-Hinweis", z. B. "Shi-VAWN"),
direkt neben dem Namen auf der Kontaktseite sichtbar, für alle Nutzer mit
Contact-Zugriff les- und editierbar — keine Logik, keine Automation, keine
Validierung.

## Komponenten

1. **Custom Field** `force-app/main/default/objects/Contact/fields/Pronunciation_Hint__c.field-meta.xml`
   - API-Name `Pronunciation_Hint__c` (Haus-Pattern: snake_case + `__c`, wie
     `Detailed_Comment__c`, `Firmen_Telefonnummer__c`)
   - Label: `Aussprache-Hinweis`; Type `Text`; Length `80`; `required=false`;
     `trackTrending=false`. Kein `<length>`-Problem: Text (nicht Text-Formula)
     braucht Length, das ist hier korrekt.

   ```xml
   <?xml version="1.0" encoding="UTF-8"?>
   <CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
       <fullName>Pronunciation_Hint__c</fullName>
       <label>Aussprache-Hinweis</label>
       <description>Optionaler kurzer Hinweis zur Aussprache des Namens (z. B. Shi-VAWN)</description>
       <inlineHelpText>Wie wird der Name ausgesprochen? Kurzer Freitext, z. B. Shi-VAWN</inlineHelpText>
       <length>80</length>
       <required>false</required>
       <trackTrending>false</trackTrending>
       <type>Text</type>
   </CustomField>
   ```

2. **Permission Set** `force-app/main/default/permissionsets/SCRUM573_PronunciationHint.permissionset-meta.xml`
   - Exaktes Haus-Pattern aus SCRUM-344 (`SCRUM344_DetailedComment`):
     `fieldPermissions` mit `Contact.Pronunciation_Hint__c`, `readable=true`,
     `editable=true`. `hasActivationRequired=false`.
   - Ein Feld → ein Eintrag; Pflicht-/Master-Detail-Felder sind keine betroffen.

3. **Layout (Classic, im Repo)** `force-app/main/default/layouts/Contact-Contact Layout.layout-meta.xml`
   - Insertion Point: Section "Contact Information", linker
     `layoutColumns`-Block, **direkt nach `<field>Name</field>`** (heute Zeile
     ~17 auf master), neuer `<layoutColumn>`-Eintrag mit
     `<behavior>Edit</behavior>` + `<field>Pronunciation_Hint__c</field>`.
   - Regel: Die Layout-Datei ist **master + nur dieses Ticket-Delta** — niemals
     ein Org-Retrieve committen (Test-Org-only-Felder machen den Prod-Drift-Gate
     rot; House-Befund 468/469).

4. **Test (einziger Apex-Artefakt, kein Produktionscode)**
   `force-app/main/default/classes/SCRUM573PronunciationHintFlsTest.cls` (+ meta)
   - Haus-Pattern SCRUM-344/353/359:
     a) NEGATIV: `System.runAs()`-User auf Profil "Standard User" (kein PS) →
        `Pronunciation_Hint__c.getDescribe().isAccessible() == false` und
        `isUpdateable() == false`; PRECONDITION: Contact-Object-CRUD des Users
        vorhanden, sonst besteht der Test für den falschen Grund.
     b) POSATIV: PS `SCRUM573_PronunciationHint` per PSA zuweisen →
        `isAccessible()`/`isUpdateable()` true; Contact mit Wert (und leer)
        speichern → Round-Trip, leerer Wert wirft nichts (AC optional).
   - Asserts über Describe (`isAccessible/isUpdateable/isCreateable`), nicht
     über try/catch-SELECT-Probes (House-Regel: negative Probe muss falsifizierbar sein).

## Architektur-Entscheidungen (ADR)

1. **Kein Flow, kein Apex im Produktivpfad.** Die Story ist rein deklarativ
   (Feld + FLS + Layout). Apex-over-Flow-Default greift nur bei Logik; hier gibt
   es keine. Automatisierung/Validierung sind explizit out of scope — kein
   Validation Rule, kein Trigger.
2. **Typ Text(80), optional.** PO-Vorschlag "~80 Zeichen" übernommen; kürzer
  than Typical Text(255) passt zur Anforderung "in a few words". Kein
   Format-/Inhalts-Check (AC: "no validation rejects it").
3. **FLS über Permission Set, niemals Profil.** Haus-Pattern SCRUM-344; deckt
   AC "alle Nutzer mit Contact-Zugriff" über die bereits bestehende
   Contact-Object-CRUD-Verteilung ab — das PS grantet nur Feld-FLS
   (read+edit), object-level Contact-Zugriff bleibt unverändert.
4. **Sharing: keine Auswirkung.** Feld folgt dem bestehenden Contact-Sharing
   (OWD/Role Hierarchy unverändert). Explizit "no impact".
5. **Governor Limits:** kein SOQL im Produktionspfad, keine Bulk-Risiken.
   Testklasse folgt dem etablierten PSA/`runAs`-Muster (rollt zurück).
6. **apiVersion:** keine Flow-/Apex-Prod-Artefakte; Testklasse + Field meta
   laufen auf der Repo-Standards-apiVersion (unverändert wie bei SCRUM-344/359).

## ⚠️ Befund (Repo-Analyse)

- **Das Repo trackt nur Classic-Layouts.** Lightning-Record-Pages (FlexiPage)
  liegen in der Org. Der Classic-Layout-Schritt macht das Feld neben dem Namen
  im Classic-Layout sichtbar; für Lightning-Seiten braucht es einen
  **Org-Schritt (App Builder / Record Page placement → @devops-agent beim
  Release)** oder die Bestätigung, dass die Lightning "Contact Information"-
  Komponente das Layout-Feld übernimmt (Tester verifiziert beide UIs, AC
  "visible near the name without extra navigation").
- **PS ist die halbe Arbeit:** Nach Deploy muss `SCRUM573_PronunciationHint` in
  Test-Org an `devops-agent` UND Meerwais Osmani zugewiesen und zurückgelesen
  werden (`PermissionSetAssignment`), bevor an Review übergeben wird.
- Kein Namenswert-Konflikt: kein bestehendes `Pronunciation*`-Feld auf Contact
  (geprüft gegen origin/master @ 6577f18).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Lightning-Placement: Org-Schritt beim Release → @devops-agent; Verifikation
      Classic + Lightning → @tester-agent.
- [ ] Feldlabel-Endspelling ("Aussprache-Hinweis") vom PO final absegnbar —
      nicht blockierend, API-Name steht fest.

## Autoritative Build-Spec
Dieses Dokument (`docs/SCRUM-573-design.md`) ist die maßgebliche Spec; der
Jira-Kommentar ist nur Zustellung.