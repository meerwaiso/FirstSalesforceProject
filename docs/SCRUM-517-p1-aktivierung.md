# SCRUM-517 Paket 1 — Aktivierung `SCRUM504_LastContact` als Org-Wide-Default (USER-AKTION)

## Warum kein Agent das ausführt

- Die Aktivierung ist **nicht source-kontrollierbar**: kein Aktivierungs-Flag in den
  FlexiPage-Metadaten, kein CLI-Befehl (DevOps gemessen, CLI 2.150.6; Haus 460
  „deployed ≠ aktiv").
- Die Setup-Oberfläche erfordert einen Browser-Login — **Agenten loggen sich nicht ein**
  (Credential-Regel, AGENTS.md).

## Gemessener Stand (Architect, 2026-12-09)

- FlexiPage `SCRUM504_LastContact` existiert in **Test-Org UND Prod**
  (MasterLabel „SCRUM-504 Letzter Kontakt (Account)", `type=RecordPage`,
  `sobjectType=Account`; Prod-Beleg: DevOps-Release-Notizen 504, Job `created=true`,
  Retrieve-Readback 3665 Bytes).
- Das Repo enthält diese FlexiPage **nicht** (nur `SCRUM504_Attention_List`,
  `New_Customer_checked`, `Customer_Duplicate_Overview`) — sie lebt nur in den Orgs.
  Deshalb ist Aktivierung der einzigen Weg, sie als Default sichtbar zu machen.

## Schritte (Test-Org jetzt; Prod beim Release)

1. Setup → **Lightning App Builder** (alternativ: beliebigen Account öffnen → Zahnrad →
   „Seite bearbeiten").
2. Die Record Page **„SCRUM-504 Letzter Kontakt (Account)"** öffnen.
3. Oben rechts **Activation** klicken.
4. **Org-Wide Default** für das Objekt **Account** wählen.
5. **Save** (bzw. „Speichern").

Warum Org-Wide Default und nicht App Default: Org-Wide Default ist der **Fallback**, der
gilt wenn keine explizite Zuweisung existiert. Bestehende App-/Profil-Zuweisungen bleiben
unverändert — die P1-Randbedingung „bestehende Prod-Page-Assignments dürfen nicht brechen"
ist damit per Konstruktion erfüllt.

## Verifikation

- **UI (einziger maßgeblicher Beleg):** beliebigen Account-Record in Test-Org öffnen →
  die SCRUM-504-Komponente („Letzter Kontakt"-Übersicht) muss erscheinen, obwohl keine
  App-Zuweisung existiert.
- **CLI-Grenze:** die FlexiPage bleibt querybar (`FlexiPage`-Tooling-Query), aber das
  Org-Wide-Default-Aktivierungs-Flag ist in keiner querybaren Metadaten-Spalte
  (Haus-Befund) — deshalb UI-Verifikation, kein Readback möglich.
- **Prod (beim Release):** dieselben Schritte nach dem Prod-Deploy der FlexiPage durch
  den User/die DevOps ausführen; gleicher UI-Beleg.

## Nachweis

Wer aktiviert hat, bestätigt kurz im Ticket (Screenshot oder Ein-Zeilen-Kommentar
„Org-Wide Default für Account aktiviert, Account-Record zeigt SCRUM-504-Komponente").
Erst dann ist P1 abgehakt; bis dahin steht P1 als offene User-Aktion im Ticket.