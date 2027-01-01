// SCRUM-581 LAUF (Tester) -- Live-Aufrufe des Controllers (on-demand,
// KEIN Scheduler/Batch -- Design-Entscheidung 25280). CLI hat die PS
// (PSA-Readback 25281: devops-agent + Meerwais Osmani).
TrainingReportController.ReportData feb = TrainingReportController.getReport('2027-02');
System.debug('581_FEB|status=' + feb.status + '|ym=' + feb.yearMonth);
for (TrainingReportController.DateFillRow r : feb.fillByDate) {
    System.debug('581_FEB_TAG|' + r.dateLabel + '|' + r.courseTitle + '|cap=' + r.capacity
        + '|booked=' + r.booked + '|rate=' + r.fillRate);
}
for (TrainingReportController.CourseFillRow r : feb.fillByCourse) {
    System.debug('581_FEB_KURS|' + r.courseTitle + '|cap=' + r.capacityTotal
        + '|booked=' + r.bookedTotal + '|rate=' + r.fillRate);
}
System.debug('581_FEB_ZAHLEN|noShow=' + feb.noShowCount + '|train=' + feb.trainingRevenue
    + '|fee=' + feb.feeRevenue);
for (TrainingReportController.GapRow r : feb.gapList) {
    System.debug('581_FEB_GAP|' + r.accountName + '|' + r.modelName);
}
// Default-Monat-Kontrolle: letzter abgeschlossener Monat = 2026-12
// (LWC-Formel monthlyTrainingReport.js Z.7: getMonth()-1).
TrainingReportController.ReportData dez = TrainingReportController.getReport('2026-12');
System.debug('581_DEZ|status=' + dez.status + '|noShow=' + dez.noShowCount
    + '|train=' + dez.trainingRevenue + '|fee=' + dez.feeRevenue + '|gap=' + dez.gapList.size());
// Format-Gate: null -> ERROR
TrainingReportController.ReportData bad = TrainingReportController.getReport(null);
System.debug('581_BAD|status=' + bad.status);
System.debug('DONE581_RUN');