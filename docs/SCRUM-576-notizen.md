# SCRUM-576 Notizen (architect-agent)

- Base: origin/master @ d72aae8 (574+575 gemergt, verifiziert via gh pr view 318 = MERGED 14:17 UTC + git log).
- Worktree: wt-576, Branch feature/SCRUM-576-cancellation-fees. Shared checkout liegt auf feature/SCRUM-424 mit fremden Modifikationen.
- Feiertag__c (SCRUM-550): Felder Bezeichnung__c + Datum__c, OWD Read, Pflege via SCRUM550_Innendienst. Wird read-only (SYSTEM_MODE-Query) fuer Werktag-Ausschluss genutzt.
- Singleton-Config-Hauspattern: Discount_Approval_Config__c (SCRUM-509) — "Genau ein Datensatz (Trigger-Validierung)", OWD Private, App-UI-Pflege. Vorbild fuer Training_Fee_Policy__c. MDT-Alternative (SCRUM428/562 Configs) NICHT gewaehlt: MDT-Pflege = Deploy, kein Manager-UI.
- Currency-Hauspattern: Price__c = Currency(12,2).
- PO-Kommentar 25197: lesen = booking staff/account team/manager; Policy-Edit = manager/admin; Waiver = manager only + Grund Pflicht; FLS: Betaege business-confidential, NICHT fuer Trainer/allgemeine Staff; Sharing wie Buchungen; keine PII ausser Buchungsreferenz.
- Interpretations-Flag (non-blocking): "lesen: booking staff" + "Betraege nicht fuer general staff" → Staff liest Datensatz (Status/Grund/Waiver-Flag), Betragsfelder nur Management. Ein-Line-Fix (2 fieldPermissions) falls PO anders meint.
- Werktagsregel EXAKT: N = Werkstage strikt zwischen Stornotag und Kurstermin (beide Tage zaehlen NICHT); Mo-Fr ohne Feiertag; N>=10 frei, N<=3 voll, sonst haelfte. Grenzfall: Storno am/nach dem Termin → N=0 → voll.
- Ruling-1-Erbe aus 575: firmeninitiierte Stornos kosten nichts → Cancellation_Reason__c=Company auf der Buchung, Fee=0.
- 582-Naht: Fee-Hook ist after-UPDATE (Transition); migrierte Zeilen mit explizitem Cancelled-Status feuern keine Transition → keine Fee-Datensaetze fuer Historie (gewuenscht).
- Design-Doc: docs/SCRUM-576-design.md (dieser Branch).