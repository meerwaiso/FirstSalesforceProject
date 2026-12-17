/**
 * SCRUM-536 — Fair Lead Distribution: E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC4: Ein queue-eigener Lead ist auf der Record-Page mit der Queue als
 *    Owner sichtbar ("Sales Ops sieht die Queue-Leads"); die Zählbarkeit
 *    kommt aus dem SOQL-Counter im Preflight (queue-eigener Lead >= 1).
 *  - AC8: Report "SCRUM536_Lead_Fairness" — "Total Records" trifft den
 *    SOQL-Zähler aller diesen Monat vertriebenen Leads exakt (Haus 529:
 *    Stabilitäts-Polling, Zwischenwerte während der Report-Ausführung),
 *    plus Kontroll-Assertion, dass die Regions-Gruppierung rendert.
 *  - AC1 (org-Ebene, datengetrieben): Germany-Lead -> Region aus dem
 *    Country-Mapping, Reason 'Country', Owner = Roster-Rep.
 *
 * AC2/AC3/AC5/AC6/AC10: Apex (SCRUM536CountryMappingTest / AbsenceSkipTest /
 * RedistributionTest / FairDistributionFlsTest) — eigener Lauf 707WU00001b4mW7
 * (34/34), Ergebnisse in der Deckungstabelle im Jira-Kommentar.
 * AC4 queue->user Hand-Move: Org-Beleg per CLI 2026-12-17 (ADR-3-Typ-Guard:
 * Owner_Prev__c bleibt null) + rd05 (Apex, inkl. ConvertLead).
 *
 * Fixtures: die Spec seedit ihre EIGENE Familie (sweep + seed in beforeAll,
 * sweep in afterAll) — Region 'TEST-SCRUM536-DACH' mit Countries__c
 * 'Germany, Austria, Switzerland', Roster-Zeile für den CLI-User, ein Lead
 * Country='Italy' (-> Queue) und einer Country='Germany' (-> Rep).
 * Queue-Id und Report-Id werden dynamisch per SOQL aufgelöst (keine Ids
 * hardcodiert — Dev-Orgs werden recreated).
 *
 * CLI-Muster (gemessen 2026-12-17): `sf data create record --values` nimmt
 * EIN Argument; Leerzeichen in Werten werden single-gequotet.
 */
import { test, expect, Page, Frame } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordPage, openDetailsTab } from './record-page';

const ORG = 'devops-agent@cline.test';
const REGION_NAME = 'TEST-SCRUM536-DACH';
const QUEUE_DEVELOPER = 'SalesOps_Fallback';
const REPORT_DEVELOPER = 'SCRUM536_Lead_Fairness';
const LEAD_QUEUE = 'TEST536E2E-QUEUE';
const LEAD_DE = 'TEST536E2E-DE';
const COMPANY = 'TEST-SCRUM536';

function sfJson(args: string): any {
  const raw = execSync(`FORCE_COLOR=0 NO_COLOR=1 sf ${args}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

function soql(q: string): any[] {
  const recs = sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.records;
  return recs ?? [];
}

function soqlCount(q: string): number {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.totalSize;
}

function soqlOne(q: string, what: string): any {
  const recs = soql(q);
  if (recs.length === 0) throw new Error(`SOQL lieferte 0 Zeilen (${what}): ${q}`);
  return recs[0];
}

function sfCreate(obj: string, values: string): string {
  const res = sfJson(`data create record -o ${ORG} -s ${obj} --values ${JSON.stringify(values)} --json`).result;
  if (!res || res.success !== true) throw new Error(`Create ${obj} fehlgeschlagen: ${JSON.stringify(res)}`);
  return res.id;
}

function sfDeleteIds(obj: string, ids: string[]): void {
  for (const id of ids) {
    execSync(`FORCE_COLOR=0 NO_COLOR=1 sf data delete record -o ${ORG} -s ${obj} -i ${id}`, {
      encoding: 'utf-8',
      stdio: ['pipe', 'pipe', 'pipe'],
    });
  }
}

/** Fixture-Familie restlos entfernen (Leads zuerst — Region hat Kinder). */
function sweep(): void {
  sfDeleteIds('Lead', soql(`SELECT Id FROM Lead WHERE LastName LIKE 'TEST536E2E%'`).map((r) => r.Id));
  sfDeleteIds('DiscountApprovalManager__c', soql(`SELECT Id FROM DiscountApprovalManager__c WHERE Region__r.Region_Name__c='${REGION_NAME}'`).map((r) => r.Id));
  sfDeleteIds('SalesRegionAssignment__c', soql(`SELECT Id FROM SalesRegionAssignment__c WHERE Region_Name__c='${REGION_NAME}'`).map((r) => r.Id));
}

/**
 * Das "Try the new … Setup"-Guidance-Dialog deckt Record-Page-Buttons ab
 * (House 4c). Der TITEL ist nicht fix — gemessen 2026-12-17 (SCRUM-536-Lauf):
 * "Try the new Field Service Setup". Darum breiter Matcher + Dismiss-Button.
 */
async function dismissGuidance(page: Page) {
  const dlg = page.getByRole('dialog', { name: /Try the new/i });
  if ((await dlg.count()) > 0) {
    const dismiss = dlg.getByRole('button', { name: /Dismiss/i }).first();
    if ((await dismiss.count()) > 0) {
      await dismiss.click({ timeout: 5000 }).catch(() => {});
    } else {
      await dlg.getByRole('button').first().click({ timeout: 5000 }).catch(() => {});
    }
    await page.waitForTimeout(500);
  }
}

/** Page-Aria-Snapshot pollen bis ein Needle auftaucht (Haus 4b2/529). */
async function snapshotUntil(page: Page, needle: RegExp, budgetMs = 45000): Promise<string> {
  const deadline = Date.now() + budgetMs;
  let snap = '';
  for (;;) {
    snap = await page.ariaSnapshot();
    if (needle.test(snap)) return snap;
    if (Date.now() > deadline) {
      throw new Error(`Aria-Snapshot enthaelt nach ${budgetMs / 1000}s nicht ${needle}`);
    }
    await page.waitForTimeout(1500);
  }
}

/** Report-Frame (lightningReportApp) abwarten (Haus 477/506/529). */
async function reportFrame(page: Page, reportId: string): Promise<Frame> {
  await page.goto(`/lightning/r/Report/${reportId}/view`, { waitUntil: 'domcontentloaded' });
  await page.locator('.slds-global-header').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const deadline = Date.now() + 120000;
  for (;;) {
    const frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
    if (frame) return frame;
    if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) nicht aufgetaucht');
    await page.waitForTimeout(1000);
  }
}

test.describe('SCRUM-536 Fair Lead Distribution', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (Haus 477/506/529)
  test.setTimeout(240000);

  let queueId: string;
  let reportId: string;
  let repUserId: string;

  test.beforeAll(() => {
    sweep(); // Leak-Schutz: alte Laeufe hinterlassen nichts
    queueId = soqlOne(`SELECT Id FROM Group WHERE DeveloperName='${QUEUE_DEVELOPER}' AND Type='Queue'`, 'Queue').Id;
    reportId = soqlOne(`SELECT Id FROM Report WHERE DeveloperName='${REPORT_DEVELOPER}'`, 'Report').Id;
    repUserId = soqlOne(`SELECT Id FROM User WHERE Username='${ORG}'`, 'CLI-User').Id;

    const regionId = sfCreate('SalesRegionAssignment__c',
      `Region_Name__c=${REGION_NAME} Countries__c='Germany, Austria, Switzerland'`);
    sfCreate('DiscountApprovalManager__c', `Rep__c=${repUserId} Region__c=${regionId} Rotation_Seq__c=1`);
    sfCreate('Lead', `LastName=${LEAD_QUEUE} Company=${COMPANY} Country=Italy`);
    sfCreate('Lead', `LastName=${LEAD_DE} Company=${COMPANY} Country=Germany`);

    requireData([
      { ac: 'AC4', what: 'queue-eigener Fixture-Lead', min: 1,
        soql: `SELECT Id FROM Lead WHERE LastName='${LEAD_QUEUE}' AND OwnerId='${queueId}'` },
      { ac: 'AC1', what: 'Germany-Lead mit Reason Country in der Fixture-Region', min: 1,
        soql: `SELECT Id FROM Lead WHERE LastName='${LEAD_DE}' AND Owner_Distribution__c='Country' AND Owner_Region__c='${REGION_NAME}'` },
      { ac: 'AC8', what: 'diesen Monat vertriebene Leads (Report-Grundzahl > 0)', min: 1,
        soql: 'SELECT Id FROM Lead WHERE Owner_Distributed__c=true AND Owner_Change_On__c = THIS_MONTH' },
    ]);
  });

  test.afterAll(() => {
    sweep();
    // Leak-Check: nach dem Sweep darf keine Fixture-Zeile uebrig sein
    expect(soqlCount(`SELECT Id FROM Lead WHERE LastName LIKE 'TEST536E2E%'`), 'Lead-Leck').toBe(0);
    expect(soqlCount(`SELECT Id FROM DiscountApprovalManager__c WHERE Region__r.Region_Name__c='${REGION_NAME}'`), 'Roster-Leck').toBe(0);
    expect(soqlCount(`SELECT Id FROM SalesRegionAssignment__c WHERE Region_Name__c='${REGION_NAME}'`), 'Region-Leck').toBe(0);
  });

  test('AC1 (org): Germany-Lead landet in der Country-Region beim Roster-Rep', () => {
    // expectations direkt aus der Org — keine hardcodierten Werte
    const lead = soqlOne(`SELECT OwnerId, Owner_Distribution__c, Owner_Region__c, Owner_Distributed__c, Country FROM Lead WHERE LastName='${LEAD_DE}'`, 'Fixture-DE-Lead');
    expect(lead.Country).toBe('Germany');
    expect(lead.Owner_Distribution__c, 'Reason muss die Country-Regel sein').toBe('Country');
    expect(lead.Owner_Region__c, 'Region aus dem Country-Mapping').toBe(REGION_NAME);
    expect(lead.Owner_Distributed__c, 'automatischer Owner').toBe(true);
    expect(lead.OwnerId, 'Owner = der einzige Roster-Rep der Region').toBe(repUserId);
    console.log(`[AC1] Lead=${LEAD_DE} Country=${lead.Country} Region=${lead.Owner_Region__c} Reason=${lead.Owner_Distribution__c} Owner=${lead.OwnerId} (Roster-Rep)`);
  });

  test('AC4: queue-eigener Lead ist auf der Record-Page mit der Queue als Owner sichtbar', async ({ page }) => {
    const lead = soqlOne(`SELECT Id, OwnerId, Owner_Distribution__c FROM Lead WHERE LastName='${LEAD_QUEUE}'`, 'Fixture-Queue-Lead');
    expect(lead.OwnerId, 'Vorbedingung: Lead ist queue-eigen').toBe(queueId);

    // Gemessen 2026-12-17: die Lead-Record-Page oeffnet auf Activity; das
    // Highlight-Panel traegt KEIN Owner-Feld (Title/Company/Phone/Email).
    // Owner steht auf dem Details-Tab -> House-Helper dismiss + Details.
    await openRecordPage(page, `/lightning/r/Lead/${lead.Id}/view`);
    await dismissGuidance(page);
    await openDetailsTab(page);
    // Kontroll-Assertion: wir sind auf dem RICHTIGEN Record (Name steht im
    // Highlight-Panel, tabunabhaengig), danach ist das Queue-Display belastbar
    // (House 4e: Zero nur mit Kontrolle).
    await snapshotUntil(page, new RegExp(LEAD_QUEUE));
    const snap = await snapshotUntil(page, new RegExp(QUEUE_DEVELOPER));
    expect(snap).toContain(QUEUE_DEVELOPER);
    console.log(`[AC4] Queue-Lead ${lead.Id} OwnerId=${lead.OwnerId} (=Queue ${queueId}); Details-Tab-Snapshot zeigt '${QUEUE_DEVELOPER}'`);
  });

  test('AC8: Report-Total trifft den SOQL-Zaehler, Regions-Gruppierung rendert', async ({ page }) => {
    const soqlTotal = soqlCount('SELECT Id FROM Lead WHERE Owner_Distributed__c=true AND Owner_Change_On__c = THIS_MONTH');
    expect(soqlTotal, 'SOQL-Vorbedingung: vertriebene Leads dieses Monats muessen existieren').toBeGreaterThan(0);

    const frame = await reportFrame(page, reportId);
    // "Total Records N" pollen — Zwischenwerte rendert die Seite waehrend der
    // Ausfuehrung (Haus 529): zwei Lesen im Abstand 4 s muessen gleich sein.
    const deadline = Date.now() + 120000;
    let text = '';
    let reported = -1;
    let stable = -1;
    for (;;) {
      text = await frame.evaluate(() => document.body.innerText);
      const m = text.match(/Total Records\s+([\d.]*)/);
      if (m && m[1]) {
        const v = parseInt(m[1].replace(/[^\d]/g, ''), 10);
        if (v === stable) { reported = v; break; }
        stable = v;
      }
      if (Date.now() > deadline) {
        throw new Error(`Report-Total bleibt instabil/ausbleibend (letzter Wert ${reported === -1 ? 'keiner' : stable}; SOQL sagt ${soqlTotal})`);
      }
      await page.waitForTimeout(4000);
    }
    expect(reported, `Report-Total muss dem SOQL-Zaehler (${soqlTotal}) exakt entsprechen`).toBe(soqlTotal);
    // Kontroll-Assertion: die FLAT-Gruppierung nach Owner_Region__c rendert —
    // der Fixture-Regionswert muss als Gruppen-Kopf im Frame auftauchen.
    expect(text, 'Gruppierung nach Region (Owner_Region__c) muss rendern').toContain(REGION_NAME);
    console.log(`[AC8] SOQL-Zaehler=${soqlTotal} Report-Total=${reported} (stabil); Gruppierung '${REGION_NAME}' im Frame`);
  });
});
