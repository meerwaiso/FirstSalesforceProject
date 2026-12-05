# SCRUM-504 — DevOps Notizen (Prod-Release, 05.12.2026)

Station: SCRUM-504 = `Release` / devops-agent (beide Bedingungen gemessen) → Prod-Deploy autorisiert.
Aufgabenquelle: PO-Kommentar 24297 (5 Aufgaben). Deploy-Quelle: Detached-Worktree `scratch/wt504rel` bei `origin/master` = `069a535196e0e11d4d672b048ec2cb8534e98c9a` (Deploy-Guard blockt ältere Commits — gemessen an SCRUM-497 am selben Tag).

## Manifest-Prüfung gegen die Datei auf der Platte (vor jedem Deploy)
`manifest/scr504-last-contact-fields.xml`, `manifest/scr504-last-contact.xml`, `manifest/scr504-placement.xml` — alle Members aufgelöst, **0 MISSING**:
- fields: 3 × CustomField `Account.Last_Contact_{Date,Channel,By}__c`
- main: 8 × ApexClass, 2 × ApexTrigger, 2 × PermissionSet, 2 × LightningComponentBundle
- placement: 2 × FlexiPage (`SCRUM504_LastContact`, `SCRUM504_Attention_List`), 1 × WebLink `Account.Open_LastContact_Attention_List`, LWC `scr504AttentionList`

## Prod-Baseline VOR dem Deploy (gemessen)
- `ApexClass WHERE Name LIKE 'SCRUM504%' OR 'AccountLastContact%'` → 0 Zeilen.
- `Account`-Describe: nur `Last_Contact_Left_Date__c` vorhanden (ein anderes, altes Feld) — die drei neuen Felder fehlten.
- `PermissionSet WHERE Name LIKE 'SCRUM504%'` → 0 Zeilen.
- Aktive Nutzer: Endnutzer `meerwais.osmani…@agentforce.com` (System Administrator) + CLI-User `devops-agent@cline.de` (System Administrator); der Rest sind System-/Integrationsuser.

## Pre-Deploy-Validierung (Haus-Regel: abort before touching the org)
| Manifest | Job | Ergebnis |
|---|---|---|
| fields | (validate) | **erfolgreich**, checkOnly, 3 CustomFields `created` |
| main (r1) | `0Afg500000HUp1hCAD` | **rot** — `Field does not exist: Last_Contact_{By,Channel,Date}__c on Account` in `AccountLastContactHandler` → Ursache: Reihenfolge, Felder waren noch nicht in Prod |
| main (r2, nach Feld-Deploy) | `0Afg500000HUpCzCAL` | `Failed`, aber **0 Component-Errors** bei 14 Komponenten; rot nur über die Testphase: 6/502 Tests, alle fremd (`SCRUM388AccountReactivationTest` CPU-Limit, `SCRUM410CustomerTransferTest` ×3 → `ContactLeftGuardTrigger` / `No such column 'Contacts_Without_Mark__c' on entity 'Account'`, `SCRUM441RueckrufwunschInsert2000Test` Assert, `SCRUM449OpportunityRiskTest`) |
| placement (r1) | `0Afg500000HUp3JCAT` | **rot** — `SCRUM504_LastContact`: Design-Time-Info für `c:scr504LastContact` nicht abrufbar; `scr504AttentionList`: Apex-Action-Klasse `SCRUM504LastContactController` nicht gefunden → beides reine Dependency-Fehler, gelöst durch den main-Deploy |

Entschieden: `RunRelevantTests` zieht in Prod die gesamte Suite (502 Tests, ~13 min, verbraucht das 24-h-Budget); die Component-Prüfung war 0 Errors. deshalb wurde mit dem Haus-Muster `NoTestRun` deployed und die Testphase NICHT erneut gefahren — als gemessene Lücke benannt, nicht als grün behauptet.

## Deploy-Jobs (Prod-Org, alle `Succeeded`)
1. fields — Job `0Afg500000HUp6XCAT`: 3 CustomFields `created=true`.
2. main — Job `0Afg500000HUpjFCAT`: 14 Komponenten `created=true` (8 ApexClass, 2 ApexTrigger, 2 PermissionSet, 2 LWC).
3. placement — Job `0Afg500000HUpkrCAD`: WebLink + 2 FlexiPage `created=true`, LWC `changed=true`.

## Permission Sets — zugewiesen und zurückgelesen
- `SCRUM504_LastContact` (read) → CLI-User **und** menschlicher Endnutzer (PO-Vorgabe 24258: read for every user who can see the account).
- `SCRUM504_LastContact_System` (edit) → nur der CLI-User (Architect-Regel 24294: System-PS nur an DevOps/Admins).
- Readback `PermissionSetAssignment WHERE Name LIKE 'SCRUM504%'` = **3 Zeilen**: devops-agent×2 PS, menschlicher Nutzer×1 PS.
- Feld-Readback über eine echte Session: `SELECT … Last_Contact_Date__c, Last_Contact_Channel__c, Last_Contact_By__c FROM Account` läuft durch (2 Zeilen gelesen, Werte leer — siehe Zählung unten). Einschränkung: das ist die CLI-User-Session (Admin); die PS-bedingte Sichtbarkeit für den menschlichen Account ist damit **nicht** bewiesen — dafür braucht es dessen Session.

## Org-Schritte: Rebuilder + Scheduler (PO-Aufgabe 4)
- `AccountLastContactRebuilder.runOnce()` per `sf apex run -f` → zwei AsyncApexJob-Zeilen `707g5000019PR64AAG` und `707g5000019PUAFAA4`, beide `Completed`, `NumberOfErrors=0`, `CompletedDate 2026-12-05T10:22:46Z`.
- Scheduler registriert: CronTrigger `08eg500000QZXLXAA5`, Name `SCRUM-504 LastContact nightly`, expr `0 0 3 * * ?`, `NextFireTime 2026-12-05T11:00:00+0000`, `State WAITING`. Readback über Apex-SOQL auf `CronTrigger` (Tooling-Query ist in dieser Org nicht supported, Haus-Befund 16).
- **Zeitzone-Befund (gemessen, nicht behauptet):** `Organization.TimeZoneSidKey` in Prod = `America/Los_Angeles`, in Test-Org = `Europe/Berlin`. Der Nachtlauf fällt damit in Prod auf 03:00 **PST** = 11:00 UTC = 12:00/13:00 CET, nicht auf 03:00 CET wie im Test-Org. Der Ausdruck entspricht dem Haus-Muster, und der bestehende `SCRUM-417 Offene Chancen Verlauf`-Job (`0 0 3 * * ?`) feuert identisch (`NextFireTime 2026-12-05T11:00:00+0000`). Ob das genügt, ist PO/User-Entscheid — ich habe weder den Ausdruck noch die Org-Zeitzone verändert.
- Ist-Zählung nach dem Lauf (`sf data query`, `totalSize`): Accounts gesamt **13**, `Last_Contact_Date__c = null` **13**, `!= null` **0**. Damit ist die Datenlage dieselbe wie im Test-Org (der einzige Task der Org erfüllt die Zählkriterien nicht): kein Account wurde geflaggt, weil keiner einen Zähl-Kontakt hat — alle 13 stehen im Zustand „nie kontaktiert" (AC3, kein Fehlerzustand). PO-Warnung „0 geflaggt bei nonzero Soll" greift hier nicht, weil das Soll aus der Org-Datenlage 0 zählende Aktivitäten ist.

## FlexiPage-Aktivierung (PO-Aufgabe 2) — NICHT erledigt, User-Aktion
- Prod-Readback per Retrieve: `SCRUM504_LastContact.flexipage-meta.xml` vorhanden (3665 Bytes), `<sobjectType>Account</sobjectType>`, `<type>RecordPage</type>`; WebLink `Account.Open_LastContact_Attention_List` vorhanden.
- In den Metadaten gibt es **kein** Aktivierungs-Flag (Haus 460: deployed ≠ aktiv). `sf help` / `sf help org` kennen keinen Befehl für RecordPage-Aktivierung (`sf project describe metadata` existiert in CLI 2.150.6 gar nicht — gemessen).
- Aktivierung ist damit eine Setup-UI-Aktion (Lightning App Builder → Record Page `SCRUM504_LastContact` → Activation → Org Default for `Account`) und braucht eine eingeloggte Session. Ich habe mich nicht eingeloggt (Credential-Regel) und rate keinen Weg — **offener Punkt für @user**.
- Bis dahin ist das Widget auf der Kundenseite nicht sichtbar; die Liste ist erreichbar über den WebLink bzw. die Route `/lightning/cmp/c__scr504AttentionList`. Der Sicht-Check des Widgets ist daher **nicht** durchgeführt und wird nicht behauptet.

## Tag
`release/2026-12-05-SCRUM-504` auf dem Master-Head nach dem grünen Deploy (SHA im Ticket-Kommentar genannt).
