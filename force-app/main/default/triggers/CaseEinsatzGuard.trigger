/**
 * SCRUM-565: Fall-Sperre (Design-Komponente 1, "Fall-Sperre"): ein Fall mit
 * offenem Einsatz darf nicht geschlossen werden.
 *
 * EIGENER Trigger auf Case (Design: "eigener Trigger auf Case, da Case
 * bereits Haus-Trigger tragen kann - vor Anlage existierende Case-Trigger
 * pruefen"). Geprueft: CaseSatisfactionTrigger (after insert/update),
 * CaseOpenCountTrigger etc. - KEIN bestehender Trigger blockiert IsClosed;
 * dieser Trigger ist der einzige vor-Update-Guard auf Case.
 *
 * Regel (D6, AC-Wortlaut "geplant oder laeuft"): Fall geht von offen nach
 * Closed und ein Einsatz mit Status__c IN (Geplant, In_Einsatz,
 * Zur_Neuplanung) fuer den Fall -> addError. Anfrage blockiert NICHT (D6);
 * Zur_Neuplanung dazu, damit freigegebene Einsaetze nicht verwaist.
 * Abgeschlossene/abgesagte Einsaetze: kein Block.
 *
 * GEMESSEN 25.12.2026 (Probe G7): Trigger.new.IsClosed ist im before-Trigger
 * noch false, auch wenn Status='Closed' gesetzt wurde - die Closed-Erkennung
 * laeuft deshalb ueber den Status (EinsatzHandler.istClosedStatus).
 *
 * Logik liegt in EinsatzHandler.caseCloseGuard (bulkified, 1 SOQL pro
 * Event, kein SOQL im Loop).
 */
trigger CaseEinsatzGuard on Case (before update) {
    EinsatzHandler.caseCloseGuard(Trigger.new, Trigger.oldMap);
}