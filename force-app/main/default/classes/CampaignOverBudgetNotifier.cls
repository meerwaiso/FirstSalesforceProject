/**
 * [SCRUM-537] Over-Budget-Benachrichtigung (ADR-6): Task auf der Kampagne
 * fuer den Owner + E-Mail an den Owner, beim Uebergang IN den Over-Budget-
 * Zustand (after update) UND wenn eine Kampagne schon ueber Budget angelegt
 * wird (after insert, User-Anweisung 2026-12-17). Der Task ist das sichtbare,
 * in Apex testbare Artefakt (E-Mails sind es in Test-Org nicht —
 * EmailMessage 0 Zeilen, Deliverability); die E-Mail ist der woertliche
 * "told"-Channel (SPU-Profil: EmailSingle=true, gemessen).
 *
 * Query + Task-Insert laufen explizit im SYSTEM_MODE (SCRUM-521 ADR-3: ab
 * API 67.0 User Mode — der ausloesende User braucht weder FLS auf die
 * Kosten-Felder noch Task-CRUD-Garantien fuer den async Pfad).
 *
 * buildMessage ist SOQL-frei und rein (Empfaenger/Name/Zahlen als Parameter
 * — Haus-Pattern SCRUM428CaseConfirmation) und damit unit-testbar; sendAll
 * prüft das E-Mail-Limit vor dem Versand (Haus 428) — kein Hard-Fail bei
 * erschoepftem Limit.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public without sharing class CampaignOverBudgetNotifier {

    public static void notify(Set<Id> campaignIds) {
        if (campaignIds == null || campaignIds.isEmpty()) {
            return;
        }
        List<Campaign> camps = [
            SELECT Id, Name, OwnerId, Owner.Email, Owner.Name,
                   Planned_Budget__c, Actual_Costs__c, ROI__c
            FROM Campaign WHERE Id IN :campaignIds WITH SYSTEM_MODE];

        List<Task> tasks = new List<Task>();
        List<Messaging.SingleEmailMessage> mails =
                new List<Messaging.SingleEmailMessage>();
        for (Campaign c : camps) {
            String budget = fmt(c.Planned_Budget__c);
            String costs = fmt(c.Actual_Costs__c);
            String roi = fmt(c.ROI__c);

            // Task.WhatId acceptiert Campaign (gemessen via Task-Describe,
            // referenceTo enthaelt "Campaign", 2026-12-17).
            tasks.add(new Task(
                OwnerId = c.OwnerId,
                Status = 'Not Started',
                Priority = 'High',
                ActivityDate = Date.today(),
                Subject = 'Kampagne über Budget: ' + c.Name,
                Description = 'Die IST-Kosten der Kampagne "' + c.Name
                    + '" überschreiten das geplante Budget.\n\n'
                    + 'Geplantes Budget: ' + budget + '\n'
                    + 'IST-Kosten: ' + costs + '\n'
                    + 'ROI: ' + roi + ' %\n\n'
                    + 'Bitte prüfen und Maßnahmen einleiten.',
                WhatId = c.Id));

            Messaging.SingleEmailMessage m = buildMessage(
                c.Owner.Email, c.Owner.Name, c.Name, budget, costs, roi);
            if (m != null) {
                mails.add(m);
            }
        }
        if (!tasks.isEmpty()) {
            // SYSTEM_MODE (SCRUM-521 ADR-3): Task-Insert im async Pfad
            // unabhaengig vom FLS/Object-Recht des ausloesenden Users.
            Database.insert(tasks, false, AccessLevel.SYSTEM_MODE);
        }
        sendAll(mails);
    }

    /**
     * Rein, SOQL-frei (Haus SCRUM428CaseConfirmation): gibt null zurueck,
     * wenn der Owner keine E-Mail-Adresse hat — dann bleibt nur der Task.
     */
    public static Messaging.SingleEmailMessage buildMessage(
            String recipient, String recipientName, String campaignName,
            String budget, String costs, String roi) {
        if (recipient == null || recipient.trim().length() == 0) {
            return null;
        }
        String name = (recipientName != null && recipientName.trim().length() > 0)
                ? recipientName.trim() : 'Kampagnen-Owner';

        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
        message.setToAddresses(new List<String>{ recipient.trim() });
        message.setSubject('Kampagne über Budget: ' + campaignName);
        message.setPlainTextBody(templateBody(name, campaignName,
                budget, costs, roi));
        return message;
    }

    /** Fixer Plain-Text — keine PII ueber den Owner hinaus. */
    public static String templateBody(String name, String campaignName,
            String budget, String costs, String roi) {
        return 'Guten Tag ' + name + ',\n\n'
            + 'die IST-Kosten der Kampagne "' + campaignName + '" überschreiten\n'
            + 'das geplante Budget.\n\n'
            + 'Geplantes Budget: ' + budget + '\n'
            + 'IST-Kosten: ' + costs + '\n'
            + 'ROI: ' + roi + ' %\n\n'
            + 'Bitte prüfen Sie die Kampagne und leiten Sie Maßnahmen ein.\n\n'
            + 'Mit freundlichen Grüßen\n'
            + 'Ihr Salesforce-System';
    }

    /**
     * Versand mit E-Mail-Limit-Check vor dem Senden (Haus 428): wenn das
     * Limit erschoepft ist, wird nichts gesendet (kein Hard-Fail — der Task
     * ist das sichtbare Artefakt und liegt ready).
     */
    public static Integer sendAll(List<Messaging.SingleEmailMessage> messages) {
        if (messages == null || messages.isEmpty()) {
            return 0;
        }
        Integer emailRest = Limits.getLimitEmailInvocations()
                - Limits.getEmailInvocations();
        if (emailRest <= 0) {
            return 0;
        }
        List<Messaging.SingleEmailMessage> capped =
                new List<Messaging.SingleEmailMessage>();
        Integer upper = messages.size();
        if (emailRest < upper) {
            upper = emailRest;
        }
        for (Integer i = 0; i < upper; i++) {
            capped.add(messages.get(i));
        }
        Messaging.SendEmailResult[] res = Messaging.sendEmail(capped);
        Integer ok = 0;
        for (Messaging.SendEmailResult r : res) {
            if (r != null && r.isSuccess()) {
                ok++;
            }
        }
        return ok;
    }

    /** Zahl als lesbare Zeichenkette (null -> 0). */
    private static String fmt(Decimal value) {
        Decimal v = value == null ? 0 : value;
        return v.toPlainString();
    }
}
