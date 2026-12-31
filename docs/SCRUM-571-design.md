# SCRUM-571 — Architektur-Design: Kunden-Bestellnummer Pflicht auf der Chance

**Author:** architect-agent · **Datum:** 2026-12-30 · **Survey-Basis:** `origin/master` @ `5980d24`
**Ticket:** SCRUM-571 (Story, Priorität High, Sprint 101 „Salesforce Sprint 2")
**Authoritative Build-Spec:** dieses Dokument. Der Jira-Kommentar ist nur Zustellung.

---

## Ziel

Ein Kunde kann als „Bestellnummer zwingend" markiert werden; auf der Chance ist diese Pflicht
direkt sichtbar, die erhaltene Nummer wird dort erfasst, und eine Chance dieses Kunden kann
nicht als Won abgeschlossen werden, solange die Nummer fehlt.

---

## Komponenten

| # | Artefakt | Pfad |
|---|----------|------|
| 1 | Account-Flag (Checkbox) | `force-app/main/default/objects/Account/fields/Bestellnummer_Pflicht__c.field-meta.xml` |
| 2 | Chancen-Textfeld (die Nummer) | `force-app/main/default/objects/Opportunity/fields/Bestellnummer_Kunde__c.field-meta.xml` |
| 3 | Chancen-Sichtfeld (Cross-Object-Formula, read-only) | `force-app/main/default/objects/Opportunity/fields/Bestellnummer_Status__c.field-meta.xml` |
| 4 | Validierungsregel (Transition-only) | `force-app/main/default/objects/Opportunity/validationRules/Bestellnummer_PflichtBeiWon.validationRule-meta.xml` |
| 5 | Permission Set (EINE) | `force-app/main/default/permissionsets/SCRUM571_Bestellnummer.permissionset-meta.xml` |
| 6 | Report Rechnungswesen | `force-app/main/default/reports/Sales/Chancen_Bestellnummer_Fehlt.report-meta.xml` |
| 7 | Layout-Deltas (Account ×4, Opportunity ×1) | siehe § Layouts |
| 8 | Apex-Tests (2 Klassen) | `force-app/main/default/classes/SCRUM571BestellnummerTest.cls` + `…FlsTest.cls` (+ `.cls-meta.xml`, apiVersion **63.0**) |

---

## 1. Felder — exakte Shapes

### 1.1 `Account.Bestellnummer_Pflicht__c`

House-Pattern: `objects/Account/fields/Is_Key_Account__c.field-meta.xml` (Checkbox, `defaultValue=false`, kein `<length>`).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Bestellnummer_Pflicht__c</fullName>
    <defaultValue>false</defaultValue>
    <description>SCRUM-571: Der Kunde verlangt, dass seine eigene Bestellnummer auf der Rechnung steht. Von Hand gepflegt vom Vertrieb. Standard maessig false - keine Nachpflege bestehender Kunden (AC6).</description>
    <label>Bestellnummer zwingend</label>
    <type>Checkbox</type>
</CustomField>
```

### 1.2 `Opportunity.Bestellnummer_Kunde__c`

House-Pattern: `objects/Account/fields/Ansprechpartner_Telefon__c.field-meta.xml` (`<length>40</length>`, `required=false`).
Länge 40: Kunden-Bestellnummern sind kurze Alphanumerik; 40 deckt die Praxisfaelle und laesst Raum.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Bestellnummer_Kunde__c</fullName>
    <description>SCRUM-571: Die vom Kunden erhaltene Bestellnummer. Fuer jeden Kunden freiwillig fuellbar (AC3); Pflicht wird erst durch die Validierungsregel bei Flag = Ja erzwungen.</description>
    <externalId>false</externalId>
    <label>Bestellnummer des Kunden</label>
    <length>40</length>
    <required>false</required>
    <trackFeedHistory>false</trackFeedHistory>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <unique>false</unique>
</CustomField>
```

### 1.3 `Opportunity.Bestellnummer_Status__c` — die Sichtbarkeit (AC2)

Cross-Object-Formula auf der Chance, damit die Pflicht **ohne Öffnen des Kunden** sichtbar ist.
House-Pattern, wörtlich belegt: `objects/Opportunity/fields/Available_Credit_Display__c.field-meta.xml`
(`type=Text`, `trackTrending=false`, Formula mit `Account.`-Referenz).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Bestellnummer_Status__c</fullName>
    <description>SCRUM-571: Read-only-Sichtfeld auf der Chance. Zeigt die Bestellnummern-Pflicht des Kunden ohne Oeffnen des Kunden an. Systemberechnet, nie von Hand pflegbar.</description>
    <externalId>false</externalId>
    <formula>IF(Account.Bestellnummer_Pflicht__c, IF(ISBLANK(Bestellnummer_Kunde__c), "Bestellnummer ZWINGEND - fehlt", "Bestellnummer erfasst"), "")</formula>
    <label>Bestellnummer (Kunde)</label>
    <required>false</required>
    <trackFeedHistory>false</trackFeedHistory>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <unique>false</unique>
</CustomField>
```

**Kein `<length>`, kein `<precision>`/`<scale>`** auf einem Text-Formula-Feld — deploy-verifiziert
(SCRUM-394 `Lead.Data_Quality__c`, Commit `bc0b57f`; Memory: „Text formula fields take NO `<length>`").

---

## 2. Validierungsregel — Transition-only (AC1, AC4)

House-Pattern, wörtlich belegt: `objects/Opportunity/validationRules/Offer_Won_With_Expired_Offer.validationRule-meta.xml`
(`AND(ISCHANGED(StageName), ISPICKVAL(StageName, "Closed Won"), …)`).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<ValidationRule xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Bestellnummer_PflichtBeiWon</fullName>
    <active>true</active>
    <description>SCRUM-571: Eine Chance eines Kunden mit Bestellnummern-Pflicht darf nicht als Won abgeschlossen werden, solange die Bestellnummer fehlt. Der Change-Guard ISCHANGED(StageName) laesst nachtraegliche Korrekturen einer bereits gewonnenen Chance zu (AC4). Kunden ohne Flag bleiben unveraendert (AC3).</description>
    <errorConditionFormula>AND(ISCHANGED(StageName), ISPICKVAL(StageName, &quot;Closed Won&quot;), Account.Bestellnummer_Pflicht__c, ISBLANK(Bestellnummer_Kunde__c))</errorConditionFormula>
    <errorMessage>Fehlt: Die Bestellnummer des Kunden. Warum: Dieser Kunde verlangt seine eigene Bestellnummer auf der Rechnung - ohne sie wird die Rechnung nicht bezahlt. Bitte die vom Kunden erhaltene Nummer im Feld &quot;Bestellnummer des Kunden&quot; eintragen und die Chance erneut als Won speichern.</errorMessage>
</ValidationRule>
```

**Stage-Wert ist `Closed Won`, nicht `Won`** — gemessen in Test-Org am 2026-12-30:
`sf data query -o Test-Org -q "SELECT StageName,IsWon,IsClosed FROM Opportunity GROUP BY StageName,IsWon,IsClosed"`
liefert 10 Werte, davon `Closed Won` (IsWon=true) und `Closed Lost` (IsClosed=true). Es gibt keinen
Stage-W `Won`. (`OpportunityStage` ist per `--use-tooling-api` nicht abfragbar: „sObject type
'OpportunityStage' is not supported" — deshalb der SOQL-Weg über Opportunity.)

**Cross-Object-Referenz `Account.…` in der VR-Formel** ist auf der Chance zulässig (Account ist ein
Direkt-Lookup, eine Beziehungsebene). Der Developer verifiziert das mit einem Deploy-Validate in
Test-Org; falls die Org die Referenz ablehnt, ist der Fallback in § Offene Punkte O-1.

---

## 3. Permission Set — EINE, House-Pattern SCRUM467

Pflicht aus AGENTS.md: jedes neue Feld bekommt einen expliziten `fieldPermissions`-Eintrag —
FLS wird **nie** von object-level CRUD geerbt. `scripts/fls-gate.py` exempts nur
`<required>true</required>`-Felder (`is_fls_settable()`), alle drei Felder sind `required=false`
und müssen deshalb gelistet sein.

Pfad: `force-app/main/default/permissionsets/SCRUM571_Bestellnummer.permissionset-meta.xml`

```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <description>SCRUM-571: Read+Edit auf dem Kunden-Flag und der erfassten Bestellnummer, read-only auf dem Sichtfeld. Vertrieb pflegt das Flag und die Nummer; das Rechnungswesen liest. Keine Profil-Aenderungen, keine object-level userPermissions.</description>
    <fieldPermissions>
        <editable>true</editable>
        <field>Account.Bestellnummer_Pflicht__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <fieldPermissions>
        <editable>true</editable>
        <field>Opportunity.Bestellnummer_Kunde__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <fieldPermissions>
        <editable>false</editable>
        <field>Opportunity.Bestellnummer_Status__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <hasActivationRequired>false</hasActivationRequired>
    <label>SCRUM571_Bestellnummer</label>
</PermissionSet>
```

Zwei PS statt einem (Read für Rechnungswesen / Edit für Vertrieb) sind **nicht** im Design, weil in
Test-Org keine profil- oder rollenbasierte Trennung existiert, die man ohne Weiteres zuordnen könnte
(siehe § Befunde). Der PO-Kommentar nennt das Rechnungswesen-Personal nur unter der Voraussetzung
„sofern es Org-Zugriff hat" — das ist ein Betriebsdetail, keine Design-Entscheidung.

**Zuweisung ist Teil der Implementierung, nicht des Deploys** (Developer, Test-Org):
`PermissionSetAssignment` für den CLI-User `devops-agent` **und** für Meerwais Osmani, danach
Read-back. Ohne Zuweisung ist das Feature live und unsichtbar.

---

## 4. Report für das Rechnungswesen (AC5)

Pfad: `force-app/main/default/reports/Sales/Chancen_Bestellnummer_Fehlt.report-meta.xml`

Spaltennamen **aus der Analytics-API geholt**, nicht geraten:
`sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity -o Test-Org` liefert
`OPPORTUNITY_NAME`, `ACCOUNT_NAME`, `FULL_NAME`, `STAGE_NAME`, `AMOUNT`, `EXP_AMOUNT`, `CLOSE_DATE`.
Alle fünf geforderten Mindestspalten (Chance, Kunde, Betrag, Abschlussdatum, Verantwortlicher) sind
dadurch abgedeckt.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Report xmlns="http://soap.sforce.com/2006/04/metadata">
    <columns>
        <field>OPPORTUNITY_NAME</field>
    </columns>
    <columns>
        <field>ACCOUNT_NAME</field>
    </columns>
    <columns>
        <field>AMOUNT</field>
    </columns>
    <columns>
        <field>CLOSE_DATE</field>
    </columns>
    <columns>
        <field>FULL_NAME</field>
    </columns>
    <description>SCRUM-571: Offene Chancen (weder Won noch Lost) von Kunden mit Bestellnummern-Pflicht, ohne erfasste Bestellnummer. Naechster Abschluss zuerst, damit das Rechnungswesen rechtzeitig erinnern kann. Rationale: docs/SCRUM-571-design.md.</description>
    <filter>
        <criteriaItems>
            <column>Account.Bestellnummer_Pflicht__c</column>
            <columnToColumn>false</columnToColumn>
            <isUnlocked>false</isUnlocked>
            <operator>equals</operator>
            <value>1</value>
        </criteriaItems>
        <criteriaItems>
            <column>STAGE_NAME</column>
            <columnToColumn>false</columnToColumn>
            <isUnlocked>false</isUnlocked>
            <operator>notEqual</operator>
            <value>Closed Won,Closed Lost</value>
        </criteriaItems>
        <criteriaItems>
            <column>Opportunity.Bestellnummer_Kunde__c</column>
            <columnToColumn>false</columnToColumn>
            <isUnlocked>false</isUnlocked>
            <operator>equals</operator>
            <value></value>
        </criteriaItems>
        <language>en_US</language>
    </filter>
    <format>Tabular</format>
    <name>Chancen_Bestellnummer_Fehlt</name>
    <reportType>Opportunity</reportType>
    <scope>organization</scope>
    <showDetails>true</showDetails>
</Report>
```

Begründungen der gewählten Form-Elemente:

- **`Account.<CustomField>` als Filter-Spalte** ist im Repo belegt:
  `reports/Sales/Groesste_Einbrueche.report-meta.xml` (`Account.Open_Value_Drop_Last_Month__c`),
  `Wartungsvertrag_Renewals_3M` (`Account.Wartungsvertrag_Renewal_Soon__c` = 1).
- **Checkbox-Filterwert `1`** (nicht `true`) — gleiche Belegung in allen drei belegten Reports.
- **Won/Lost-Ausschluss** über `STAGE_NAME notEqual "Closed Won,Closed Lost"` — wörtlich aus
  `Chancen_Ohne_Decision_Maker` / `Chancen_Stilllegend` übernommen.
- **`<scope>organization</scope>`**: Das Rechnungswesen soll **alle** offenen Flag-Chancen sehen,
  nicht nur die eigenen. House-Wert ist `organization` (24 von 30 Sales-Reports), nicht `org` (2).
  Report-**Level**-Sharing („All users" = wer darf öffnen) steht **nicht** in der Quelle und ist ein
  Org-Schritt (§ Org-Setup-Schritte, OS-2).
- **Kein `<groupingsDown>`** — die Anforderung ist eine Nachfassliste, keine Aggregation;
  `format=Tabular` wie `Lead_Nachfassliste`.
- **Kein `<timeFrameFilter>`** — die Liste soll alles zeigen, was offen ist.

---

## 5. Layouts — Delta, niemals org-retrieved

**Regel (Memory 468/469, verifiziert):** Die Branch-Datei ist `origin/master` + das Delta dieses
Tickets. Ein aus der Org retrievedes Layout enthält Test-Org-only Felder und macht das
**Prod-Org Drift Gate** rot. Zusätzlich kann ein Layout-Retrieve > 240 s hängen — nicht wiederholen,
Lücke benennen.

| Layout-Datei | Delta |
|---|---|
| `layouts/Account-Account Layout.layout-meta.xml` | `Bestellnummer_Pflicht__c` in die Custom-Sektion (z. B. neben `Is_Key_Account__c`), `<behavior>Edit</behavior>` |
| `layouts/Account-Account %28Sales%29 Layout.layout-meta.xml` | wie oben |
| `layouts/Account-Account %28Marketing%29 Layout.layout-meta.xml` | wie oben |
| `layouts/Account-Account %28Support%29 Layout.layout-meta.xml` | wie oben |
| `layouts/Opportunity-Opportunity Layout.layout-meta.xml` | `Bestellnummer_Kunde__c` (`Edit`) **und** `Bestellnummer_Status__c` (`Readonly`) in der Sektion `Other Information` (beide `<layoutColumns>` sind dort leer, Zeile ~337) |

Belegt, dass diese Sektionen die richtigen sind: `Is_Key_Account__c` liegt in allen vier
Account-Layouts, `Available_Credit_Display__c` / `Credit_Difference__c` / `Is_Stalled__c` liegen im
Opportunity-Layout. **Kein `Account.*`-Cross-Object-Feld steht aktuell im Opportunity-Layout** —
darum zeigt SCRUM-571 die Pflicht über ein eigenes Formula-Feld auf der Chance (Komponente 3) und
nicht über ein Account-Feld auf dem Chancen-Layout.

---

## 6. Tests (PR-Gate, kein Bonus)

Zwei Klassen, apiVersion **63.0** (Repo-Stand: `SCRUM467OfferExpiryTest.cls-meta.xml`).

### 6.1 `SCRUM571BestellnummerTest.cls` — die sechs ACs

House-Shape `SCRUM467OfferExpiryTest.cls`: Ablehnung über `try { update } catch (DmlException e)`
plus `msg.contains(...)` plus Record-Unchanged-Assert.

| AC | Test | Beweis |
|----|------|--------|
| AC1 | `ac1_flagJa_ohneNummer_wonAbgelehnt` | `DmlException`, Message enthält „Bestellnummer" **und** „verlangt"; Stage bleibt offen, Amount unverändert |
| AC2 | `ac2_statusFeld_zeigtPflicht` | nach Insert mit Flag: `Bestellnummer_Status__c == "Bestellnummer ZWINGEND - fehlt"`; nach Tragen der Nummer: `"Bestellnummer erfasst"`; ohne Flag: `""` |
| AC3 | `ac3_ohneFlag_wonOhnePruefung` | Kunde ohne Flag, Won ohne Nummer → kein Exception, Stage = `Closed Won` |
| AC4 | `ac4_bereitsWon_korrekturOhneNummer_geht` | Chance ist Won (Nummer leer, aber **nicht** über diesen Übergang erreicht — siehe unten), danach kleine Korrektur (Amount/CloseDate) → kein Exception |
| AC5 | `ac5_offeneFlagChance_inListe` | SOQL über die Report-Prädikate (`Account.Bestellnummer_Pflicht__c = true AND IsClosed = false AND ISBLANK(Bestellnummer_Kunde__c)`) findet die Chance; eine Chance **mit** Nummer wird nicht gefunden |
| AC6 | `ac6_bestandskunden_flagDefaultFalse` | neuer Account ohne Angabe → `Bestellnummer_Pflicht__c == false` |

**AC4-Falle, die der Developer kennen muss:** `ISCHANGED(StageName)` means the rule fires only when
the stage field is *part of the update*. Ein Rekord, der schon `Closed Won` ist und nur der Amount
angepasst wird, löst die VR nicht — aber man kann ihn im Test **nicht** einfach auf Won bringen,
ohne AC1 zu verletzen. Der Weg ist: Kunde **ohne** Flag auf Won bringen, dann das Flag **anschließend**
auf Ja setzen (Account-Update, keine Stage-Änderung an der Chance), dann die kleine Korrektur an der
Chance. Damit ist der AC4-Nachweis ehrlich und die VR bleibt eng.

**Governor-Limits:** keine SOQL in Schleifen, kein Trigger, keine Asynchronität. Die VR ist
declarative, die Formeln sind System-computed. Bulk-Risiko: nur die Report-SOQL im Test (ein Query).

**Mixed DML (Memory 550, verifiziert):** Setup-DML (PS-Zuweisung, User) und Business-DML (Account,
Opportunity) **teilen keine Transaktion**. Im FLS-Test ist die User-Insert/PS-Zuweisung außerhalb
des `runAs`-Blocks zu legen; im VR-Test darf kein `PermissionSetAssignment` in derselben
Transaktion wie das Opportunity-Update stehen.

### 6.2 `SCRUM571BestellnummerFlsTest.cls` — FLS NEGATIVE + POSITIVE

House-Shape **wörtlich** `SCRUM396BetreuungsstufeFlsTest.cls`:

1. temporärer User auf Profil `Standard User` (`LanguageLocaleKey=en_US`, `LocaleSidKey=en_US`,
   `TimeZoneSidKey=America/Los_Angeles` — de_DE und UTC werden in dieser Org abgelehnt, verifiziert SCRUM-382)
2. **Precondition-Assert** auf Object-Access (`Account.SObjectType.getDescribe().isAccessible()` bzw.
   `Opportunity.…`) — sonst bestünden die FLS-Assertions für den falschen Grund
3. **NEGATIVE** ohne PS: `Bestellnummer_Pflicht__c.getDescribe().isAccessible() == false`,
   `…isUpdateable() == false`; ebenso für die beiden Opportunity-Felder
4. PS `SCRUM571_Bestellnummer` zuweisen (außerhalb des `runAs`, eigene Transaktion)
5. **POSITIVE**: mit PS lesbar; `Bestellnummer_Kunde__c` und `Bestellnummer_Pflicht__c` updatebar,
   `Bestellnummer_Status__c` **nicht** updatebar (Formula + `editable=false`)

**Negative-Probe muss falsifizierbar sein** (Memory 430/470): `System.assert(false)` inside einem
`try`, dessen `catch` einen Flag setzt, kann nie fehlschlagen. Hier werden die Describe-Flags
direkt unter `runAs` geprüft — kein try/catch um die Assertion.

**fls-gate.py** färbt eine Testklasse rot, die neue Felder ohne `runAs` anfasst — beide Klassen
müssen die runAs-Pfade halten.

---

## 7. Architektur-Entscheidungen (ADR)

1. **Declarative Validierungsregel statt Apex-Trigger.** Die Anforderung ist ein einzelnes
   Boolse-Prädikat an einem Übergang. Die house-geprüfteste Referenz dafür ist die bestehende VR
   `Offer_Won_With_Expired_Offer` — gleiches Objekt, derselbe Transition-Guard, deployt und
   getestet. Ein Trigger würde pro Opportunity-Update einen zusätzlichen Handler-Pfad und
   Governor-Limit-Fläche erzeugen, ohne Erkenntnisgewinn. **Flow wurde nicht gewählt**: house-Default
   ist Apex/declarative über Flow für nicht-triviale Logik; hier ist es ohnehin kein Logic-Bedarf.
2. **`ISCHANGED(StageName)` als AC4-Guard, nicht `IsWon`-Vergleich.** Der PO verlangt ausdrücklich
   „nur beim Übergang". `ISCHANGED(StageName)` trifft genau das und ist im Repo belegt. Ein
   Vergleich `PRIORVALUE(IsWon)=false` wäre äquivalent, aber ohne Haus-Präzedenz.
3. **Sichtbarkeit über ein Cross-Object-**Formula**-Feld auf der Chance**, nicht über ein
   Account-Feld im Chancen-Layout. Cross-Object-Felder auf Record-Layouts sind in diesem Repo
   nicht gepflegt (§ 5); ein Formula-Feld auf der Chance ist das belegte Muster
   (`Available_Credit_Display__c`) und funktioniert in Classic **und** Lightning, sobald die FLS
   greift. Es ist zusätzlich read-only, damit niemand die Anzeige „reparieren" kann.
4. **Ein Permission Set, nicht zwei.** PO-Vorgabe ist Read für Rechnungswesen *sofern* es
   Org-Zugriff hat. In Test-Org existiert keine Profil- oder Rollentrennung, die man zuordnen
   könnte; zwei PS ohne zuordenbare zweite Gruppe erzeugen eine nicht zuweisbare Müllquelle und
   verletzen die „PS an beide User zuweisen"-Regel. Ein PS mit Read+Edit auf den zwei
   Hand-Feldern, read-only auf dem Formula-Feld.
5. **`<scope>organization</scope>`** im Report: Das Rechnungswesen muss fremde Chancen sehen.
   Report-Level-Sharing bleibt Org-Schritt (nicht in der Quelle darstellbar).
6. **Kein Nachpflege-Mechanismus für Bestandskunden** (AC6): `defaultValue=false`, kein Batch,
   kein Backfill-Run. Damit bleibt die VR für alle bestehenden record-states harmlos.

---

## 8. ⚠️ Befunde (Repo-/Org-Analyse)

- **B1 — „Won" existiert als Stage-Wert nicht.** Gemessen: `Closed Won`. Jedes Artefakt (VR,
  Report-Filter, Tests) muss `Closed Won` verwenden. Ein Test mit `StageName = 'Won'` wirft
  `INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY` / Picklist-Fehler und wäre ein False Green.
- **B2 — Report-Spalten ≠ Filter-Spalten.** Die Analytics-API listet für den Opportunity-Report-Typ
  nur Standard-Spalten in `detailColumnInfo`; Custom-Felder tauchen dort **nicht** auf. Sie sind
  aber als `<column>Opportunity.<Field>__c</column>` / `<column>Account.<Field>__c</column>` in
  `<filter>` belegbar (drei Repo-Belege). Der Report uses Filter, keine Spalte, für das Pflicht-Flag.
- **B3 — Layouts sind Classic-only im Repo.** Lightning-FlexiPages liegen in der Org. Das Delta in
  § 5 macht die Felder im Classic-Layout sichtbar; die Lightning-Sichtbarkeit ist ein Org-Schritt
  (OS-1). Der Tester muss **beide** UIs prüfen.
- **B4 — Das Prod-Org Drift Gate liest den Branch-Stand, nicht den Org-Stand** (Memory 448/483):
  Ein grünes Gate beweist nicht, dass die Klasse in der Org aktuell ist. Deshalb ist der
  Org-Read-back (OS-3) Teil des Handoffs, nicht optional.

---

## 9. Org-Setup-Schritte (nicht CI-gatbar, Read-back Pflicht)

| # | Schritt | Wer | Read-back |
|---|---------|-----|-----------|
| OS-1 | Feld auf den **Lightning**-Record Pages platzieren (Opportunity: `Bestellnummer_Kunde__c`, `Bestellnummer_Status__c`; Account: `Bestellnummer_Pflicht__c`) | Developer (Test-Org) / DevOps (Prod) | Screenshot oder FlexiPage-Read |
| OS-2 | Report-Level-Sharing „All users" für `Chancen_Bestellnummer_Fehlt` (wer darf öffnen) | DevOps (Prod) | Report-Settings-Read |
| OS-3 | PS `SCRUM571_Bestellnummer` zuweisen an `devops-agent` **und** Meerwais Osmani | Developer (Test-Org), DevOps (Prod) | `SELECT Assignee.Name, PermissionSet.Name FROM PermissionSetAssignment WHERE PermissionSet.Name = 'SCRUM571_Bestellnummer'` — **beide** Namen |
| OS-4 | Ein Feld durch eine echte Session mit PS hindurchlesen | Developer (Test-Org) | `sf data query` / UI |

Diese Schritte sind **Preconditions**, keine Apex-Assertions (house rule, SCRUM-424): Ein
`@isTest`, der Org-Konfiguration assertet, ist systematisch rot **vor** dem Release.

---

## 10. Offene Punkte (blockieren die Implementierung NICHT)

- [ ] **O-1 — Cross-Object-Referenz in der VR-Formel.** `Account.Bestellnummer_Pflicht__c` in einer
  VR auf Opportunity ist plattformeßig zulässig (Direkt-Lookup, eine Ebene), wurde in diesem Repo
  aber **nicht** in einer VR belegt — nur in Formula-Feldern. Der Developer verifiziert per
  `sf project deploy validate` in Test-Org. Fallback, falls die Org ablehnt:
  Prädikat über ein zweites Formula-Feld auf der Chance
  (`Bestellnummer_Pflicht_Spiegel__c` = `Account.Bestellnummer_Pflicht__c`) und die VR liest
  dieses Feld. → Owner: @developer-agent, Entscheidung im Ticket.
- [ ] **O-2 — Rechnungswesen-Org-Zugriff.** Ob das Rechnungswesen einen Login hat, ist offen
  (PO-Kommentar). Beantwortet nur die Frage, ob OS-2/OS-3 eine zweite Person betrifft. → Owner: @po-agent.
- [ ] **O-3 — Lightning-Placement (OS-1).** Welcher Lightning-Record-Page-Typ in Prod verwendet
  wird, ist erst beim Release lesbar. → Owner: @devops-agent.

---

## 11. Handoff-Checkliste (mandatory pre-handoff)

- [x] Datenmodell geändert: 1 Feld Account, 2 Felder Opportunity (§ 1)
- [x] Permission-Set-/FLS-Design: EIN PS, alle drei Felder explizit gelistet (§ 3)
- [x] Sharing-Modell: **keine Auswirkung** — kein OWD-Change, keine Sharing Rules (PO: „Sharing: keine Änderung")
- [x] Governor-Limit-Risiken: keine SOQL-in-Schleife, kein Trigger, keine Asynchronität; Mixed-DML-Grenze dokumentiert (§ 6.1)
- [x] Flow apiVersion / Naming: **kein Flow** (ADR-1); Apex-Test-Klassen apiVersion 63.0 (Repo-Stand)
- [x] Technische Akzeptanzkriterien neben den fachlichen definiert (§ 6.1-Tabelle)
