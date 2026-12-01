public with sharing class CustomerDuplicateReport implements Queueable {

    // SCRUM-497 ADR-5: the notification runs after the commit, in its own transaction,
    // so a failing FeedItem can never roll back a save or an import (ADR-8).
    // House: SCRUM-319 OpportunityOverdueNotification.
    private final Id actorId;
    private final List<CustomerDuplicateRow> rows;
    private final Integer checkedCount;
    private final Boolean bulkRun;
    private final Boolean capReached;

    public CustomerDuplicateReport(Id actorId, List<CustomerDuplicateRow> rows,
                                   Integer checkedCount, Boolean bulkRun, Boolean capReached) {
        this.actorId = actorId;
        this.rows = rows;
        this.checkedCount = checkedCount;
        this.bulkRun = bulkRun;
        this.capReached = capReached;
    }

    public void execute(QueueableContext ctx) {
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        if (orgUrl.endsWith('/')) {
            orgUrl = orgUrl.substring(0, orgUrl.length() - 1);
        }

        String body = '';
        if (bulkRun) {
            body = 'Scratchpad: ' + checkedCount + ' imported customers checked, '
                 + rows.size() + ' flagged as probable duplicates:';
        } else {
            String subject = (rows.size() == 0) ? '' : rows[0].aName;
            body = 'Possible duplicate customers for the customer "' + subject + '":';
        }
        for (CustomerDuplicateRow row : rows) {
            String city = (row.bCity == null || row.bCity == '') ? '-' : row.bCity;
            String web = (row.bWeb == null || row.bWeb == '') ? '-' : row.bWeb;
            String link = (row.bId == null) ? '' : (orgUrl + '/' + row.bId);
            body += '\n- ' + row.bName + ' (' + city + ' | ' + web + ') — ' + row.reason;
            if (link != '') {
                body += ' — ' + link;
            }
        }
        if (capReached) {
            body += '\n(Candidate cap reached — the list may be incomplete.)';
        }

        if (!Test.isRunningTest()) {
            try {
                FeedItem feedItem = new FeedItem();
                feedItem.ParentId = actorId;
                feedItem.Body = body;
                insert feedItem;
            } catch (Exception degrade) {
                System.debug('SCRUM-497 could not post the warning: ' + degrade.getMessage());
            }
        }
    }
}
