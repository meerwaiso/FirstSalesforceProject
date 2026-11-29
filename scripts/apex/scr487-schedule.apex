// SCRUM-487: the nightly two-day takeover sweep needs a Scheduled Job in Test-Org.
// A deploy ships the Schedulable class, it never creates the job (SCRUM-449 trap).
System.schedule(
    'SCRUM-487 Lead Owner Takeover',
    '0 0 1 * * ?',   // 01:00 daily: measured free, the org held 02, 03, 04, 06 and two hourly jobs
    new LeadOwnerTakeoverScheduler()
);
Integer rows = 0;
try {
    for (CronTrigger c : [SELECT Id, CronExpression FROM CronTrigger]) {
        rows++;
        System.debug('CronTrigger ' + (String)c.Id + ' ' + c.CronExpression);
    }
} catch (Exception e) {
    System.debug('CronTrigger not readable in Apex: ' + e.getMessage());
}
System.debug('CronTrigger rows now: ' + rows);
