/**
 * SCRUM-531 — Marketing Consent on Contact: E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC1/AC9: Contact-Details-Tab zeigt die vier neuen Einwilligung-Felder
 *    (Marketing-Einwilligung (Status) / Einwilligungsdatum / Einwilligungsquelle /
 *    Einwilligung gültig bis); ein per Backfill gefuellter Kontakt zeigt
 *    "Keine Einwilligung" (AC1).
 *  - AC8 positiv: Edit-Affordance fuer das Statusfeld rendert fuer den
 *    Write-PS-User (CLI-User) — Negativ-beleg ist Apex
 *    SCRUM531MarketingConsentFlsTest (System.runAs, echtes FLS); ein UI-Negativ
 *    mit eingeschraenktem User ist in dieser Org nicht moeglich (2/2 Licenses).
 *  - AC7 Struktur: Report "Marketing_Konsent_Ablauf_30_Tage" oeffnet,
 *    "Total Records" trifft den SOQL-Zaehler (Gate=True UND Status=erteilt) exakt.
 *  - AC7 Daten: Fixtures F1-F4 werden zur Laufzeit angelegt (Zeilen im Report,
 *    Owner-Gruppierung, Filter-Gegenproben F3/F4) und in afterEach gesweept
 *    (SCRUM-497-Lehre: kein Fixture-Leck; Restmenge wird asserted).
 *  - AC3 Live: Fixture F5 (erteilt, Datum > 24 Monate) wird per
 *    Produktions-Batch (MarketingConsentExpiryBatch.execute — synchroner
 *    Aufruf, der Scheduler nutzt denselben Einstieg) auf abgelaufen gekippt;
 *    die Audit-Zeile muss als Automatisch mit alt/neu geloggt sein.
 *
 * Locator-Quelle: Einmal-Probe 2026-12-15 (ariaSnapshot des Details-Tabs;
 * Report-Frame lightningReportApp; Zeilenformen Haus 477/529). Die Org hat
 * KEINE Contact-FlexiPage → der Details-Tab rendert das Classic-Layout (Haus 4b).
 * Storage-Hinweis: Test-Org DataStorageMB Max=5 — Fixtures nur KB-groß.
 */
import { test, expect, Page, Frame } from '@playwright/test';
import { execSync } from 'child_process';
import { mkdirSync, writeFileSync } from 'fs';

const ORG = 'devops-agent@cline.test';
const REPORT_ID = '00OWU00000SFnRh2AL'; // Marketing_Konsent_Ablauf_30_Tage (Test-Org)
const MEERWAIS_ID = '005WU000017tBhRYAU';
const PREFIX = 'TEST-SCRUM531';

function sf(args: string): string {
  return execSync(`FORCE_COLOR=0 NO_COLOR=1 sf ${args}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
}
function sfJson(args: string): any {
  return JSON.parse(sf(args).replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}
function soqlCount(q: string): number {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.totalSize;
}
function soqlRecords(q: string): any[] {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.records;
}
function iso(d: Date): string {
  return d.toISOString().slice(0, 10);
}
function addDaysUTC(n: number): Date {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() + n);
  return d;
}
function minusMonthsUTC(d: Date, m: number): Date {
  const r = new Date(d.getTime());
  const day = r.getUTCDate();
  r.setUTCDate(1);
  r.setUTCMonth(r.getUTCMonth() - m);
  const dim = new Date(Date.UTC(r.getUTCFullYear(), r.getUTCMonth() + 1, 0)).getUTCDate();
  r.setUTCDate(Math.min(day, dim));
  return r;
}

/** Record-Page oeffnen, Shell abwarten, Details-Tab aktivieren (House 4b/529). */
async function openRecordDetails(page: Page, recordId: string): Promise<void> {
  await page.goto(`/lightning/r/Contact/${recordId}/view`, { waitUntil: 'domcontentloaded' });
  await page.locator('.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const details = page.getByRole('tab', { name: 'Details' });
  await details.waitFor({ state: 'visible', timeout: 30000 });
  await details.click();
  await page.waitForTimeout(2500);
}

/** Page-Aria-Snapshot pollen, bis ein Needle auftaucht (House 4b2). */
async function snapshotUntil(page: Page, needle: RegExp, budgetMs = 30000): Promise<string> {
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

/** Report-Frame (lightningReportApp) abwarten (House 477/506/529). */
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

/**
 * Das Report-iframe kann WHREND des polling neu erstellt werden; ein alter
 * Frame-Handle liefert dann document.body === null (Run 2026-12-15: AC7-Daten
 * rot mit 'Cannot read properties of null (reading innerText)'). Darum bei
 * jedem Zugriff den Frame neu aufloesen und body-null als leeren Text behandeln
 * — die Pollschleifen warten einfach eine Runde weiter.
 */
function freshFrame(page: Page, fallback: Frame): Frame {
  return page.frames().find((fr) => fr.url().includes('lightningReportApp')) ?? fallback;
}
async function frameText(page: Page, fallback: Frame): Promise<string> {
  try {
    return await freshFrame(page, fallback).evaluate(() =>
      (document.body ? document.body.innerText : '')
    );
  } catch {
    return '';
  }
}

// ---------------------------------------------------------------- Fixtures
let fixtureIds: string[] = [];

function createContact(name: string, status: string, date: string, source: string, owner?: string, account?: string): string {
  const vals =
    `LastName=${name} MarketingConsentStatus__c=${status} ` +
    `MarketingConsentDate__c=${date} MarketingConsentSource__c=${source}` +
    (owner ? ` OwnerId=${owner}` : '') + (account ? ` AccountId=${account}` : '');
  let out: any;
  try {
    out = sfJson(`data create record -o ${ORG} -s Contact --values "${vals}" --json`);
  } catch (e: any) {
    throw new Error(`Fixture-Create fehlgeschlagen (${vals}): ${String(e).slice(0, 400)}`);
  }
  if (!out.result || !out.result.id) {
    throw new Error(`Fixture-Create fehlgeschlagen (${vals}): ${JSON.stringify(out).slice(0, 400)}`);
  }
  fixtureIds.push(out.result.id);
  return out.result.id as string;
}

/** Sweep: Log-Zeilen der Fixtures loeschen, dann Contacts; Restmenge asserten. */
function sweepFixtures(): void {
  if (fixtureIds.length) {
    const inList = fixtureIds.map((i) => `'${i}'`).join(',');
    const logs = soqlRecords(`SELECT Id FROM MarketingConsentLog__c WHERE Contact__c IN (${inList})`);
    for (const l of logs) {
      sf(`data delete record -o ${ORG} -s MarketingConsentLog__c -i ${l.Id} --json`);
    }
    for (const id of fixtureIds) {
      sf(`data delete record -o ${ORG} -s Contact -i ${id} --json`);
    }
    fixtureIds = [];
  }
  const left = soqlCount(`SELECT COUNT() FROM Contact WHERE LastName LIKE '${PREFIX}%'`);
  expect(left, 'Sweep: keine Fixture-Restbestaende in der Org').toBe(0);
}

test.describe('SCRUM-531 Marketing Consent', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (House 477/506/529)
  test.setTimeout(240000);

  test.afterEach(() => {
    sweepFixtures();
  });

  test('AC1/AC9/AC8+: Details-Tab zeigt die Einwilligung-Felder, gefuellter Kontakt liest "Keine Einwilligung"', async ({ page }) => {
    const recs = soqlRecords(
      `SELECT Id FROM Contact WHERE MarketingConsentStatus__c = 'Keine_Einwilligung' LIMIT 1`
    );
    expect(recs.length, 'AC1-Vorbedingung: gebackfillte Kontakte muessen existieren').toBeGreaterThan(0);

    await openRecordDetails(page, recs[0].Id);
    // Gemonstert (Probe 2026-12-15): "Marketing-Einwilligung (Status) Keine Einwilligung",
    // "Einwilligungsdatum", "Einwilligungsquelle", listitem "Einwilligung gueltig bis"
    // und button "Edit Marketing-Einwilligung (Status)" fuer den Write-PS-User.
    const snap = await snapshotUntil(page, /Marketing-Einwilligung/);
    expect(snap).toContain('Marketing-Einwilligung (Status) Keine Einwilligung'); // AC1 Wert
    expect(snap).toContain('Einwilligungsdatum'); // AC9 Feld
    expect(snap).toContain('Einwilligungsquelle'); // AC9 Feld
    expect(snap).toContain('Einwilligung gültig bis'); // AC9 Ablauf-Feld (Formel)
    expect(snap).toContain('Edit Marketing-Einwilligung (Status)'); // AC8 positiv
  });

  test('AC7 Struktur: Report oeffnet, Total Records == SOQL-Zaehler (Gate=True UND Status=erteilt)', async ({ page }) => {
    const soql = soqlCount(
      `SELECT COUNT() FROM Contact WHERE MarketingConsent_Expiring_30D__c = TRUE ` +
      `AND MarketingConsentStatus__c = 'Einwilligung_erteilt'`
    );
    const frame = await reportFrame(page, REPORT_ID);
    // Total-Zeile auf STABILITAET warten (House 529: Zwischenwert beim Rendern gemessen)
    const deadline = Date.now() + 120000;
    let text = '';
    let stable = -1;
    let reported = -1;
    for (;;) {
      text = await frameText(page, frame);
      const m = text.match(/Total Records\s+(\d[\d.]*)/);
      if (m) {
        const v = parseInt(m[1].replace(/[^\d]/g, ''), 10);
        if (v === stable) { reported = v; break; }
        stable = v;
      }
      if (Date.now() > deadline) {
        throw new Error(`Report-Total bleibt instabil/ausbleibend (letzter Wert ${stable}; SOQL sagt ${soql})`);
      }
      await page.waitForTimeout(4000);
    }
    expect(text, 'Report-Titel im Frame').toContain('Marketing_Konsent_Ablauf_30_Tage');
    expect(reported, `Report-Total muss dem SOQL-Zaehler (${soql}) exakt entsprechen`).toBe(soql);
  });

  test('AC7 Daten: Report listet Gate-Fixtures nach Owner gruppiert; F3/F4 ausgefiltert', async ({ page }) => {
    // Fixture-Plan (Daten zur Laufzeit; Gate-Formel: 0 <= ExpiresOn-TODAY <= 30):
    const f1 = iso(minusMonthsUTC(addDaysUTC(15), 24)); // gate true,  +15d, Owner CLI
    const f2 = iso(minusMonthsUTC(addDaysUTC(5), 24)); //  gate true,   +5d, Owner Meerwais
    const f3 = iso(minusMonthsUTC(new Date(), 22)); //    gate false, ~+2mo
    // DEFECT SCRUM-532 (TDD — rot bis Fix): F1 bleibt OHNE AccountId, AC7 verlangt
    // ihn im Report ('alle Kontakte'). F2 bekommt eine AccountId, damit die
    // Owner-Gruppierung (CLI 1 + Meerwais 1) nach dem Fix weiterhin gilt.
    const accId = soqlRecords(`SELECT Id FROM Account LIMIT 1`)[0].Id;
    createContact(`${PREFIX}-F1`, 'Einwilligung_erteilt', f1, 'Veranstaltung');
    createContact(`${PREFIX}-F2`, 'Einwilligung_erteilt', f2, 'Web_Formular', MEERWAIS_ID, accId);
    createContact(`${PREFIX}-F3`, 'Einwilligung_erteilt', f3, 'Telefonat');
    createContact(`${PREFIX}-F4`, 'Einwilligung_widerrufen', f1, 'Schriftlich');

    // Preflight: Fixture-Plan muss in der Org so stehen (falsifizierbar)
    const recs = soqlRecords(
      `SELECT LastName, MarketingConsentStatus__c, MarketingConsent_Expiring_30D__c, OwnerId ` +
      `FROM Contact WHERE LastName LIKE '${PREFIX}-%' ORDER BY LastName`
    );
    expect(recs.length, 'vier Fixtures in der Org').toBe(4);
    const by: Record<string, any> = Object.fromEntries(recs.map((r) => [r.LastName, r]));
    expect(by[`${PREFIX}-F1`].MarketingConsent_Expiring_30D__c, 'F1 Gate muss TRUE sein').toBe(true);
    expect(by[`${PREFIX}-F2`].MarketingConsent_Expiring_30D__c, 'F2 Gate muss TRUE sein').toBe(true);
    expect(by[`${PREFIX}-F3`].MarketingConsent_Expiring_30D__c, 'F3 Gate muss FALSE sein').toBe(false);
    expect(by[`${PREFIX}-F4`].MarketingConsent_Expiring_30D__c, 'F4 Gate muss TRUE sein (Statusfilter schliesst aus)').toBe(true);
    expect(by[`${PREFIX}-F4`].MarketingConsentStatus__c, 'F4 Status widerrufen').toBe('Einwilligung_widerrufen');
    expect(by[`${PREFIX}-F2`].OwnerId, 'F2 gehoert Meerwais (Org-Scope-Beweis)').toBe(MEERWAIS_ID);

    const soql = soqlCount(
      `SELECT COUNT() FROM Contact WHERE MarketingConsent_Expiring_30D__c = TRUE ` +
      `AND MarketingConsentStatus__c = 'Einwilligung_erteilt'`
    );
    expect(soql, 'SOQL-Guard: genau die zwei Gate-TRUE-erteilt-Fixtures (F1, F2)').toBe(2);

    const cliName = soqlRecords(`SELECT Name FROM User WHERE Username = 'devops-agent@cline.test'`)[0].Name;
    const mwName = soqlRecords(`SELECT Name FROM User WHERE Id = '${MEERWAIS_ID}'`)[0].Name;

    const frame = await reportFrame(page, REPORT_ID);
    // Total auf Stabilitaet (House 529), dann Fixture-Zeilen abwarten (lazy grid)
    const deadline = Date.now() + 150000;
    let text = '';
    let stable = -1;
    let reported = -1;
    for (;;) {
      text = await frameText(page, frame);
      const m = text.match(/Total Records\s+(\d[\d.]*)/);
      if (m) {
        const v = parseInt(m[1].replace(/[^\d]/g, ''), 10);
        if (v === stable) { reported = v; break; }
        stable = v;
      }
      if (Date.now() > deadline) {
        throw new Error(`Report-Total instabil/ausbleibend (letzter Wert ${stable}; SOQL sagt ${soql})`);
      }
      await page.waitForTimeout(4000);
    }
    expect(reported, `Report-Total muss dem SOQL-Zaehler (${soql}) exakt entsprechen`).toBe(soql);

    const deadline2 = Date.now() + 120000;
    for (;;) {
      text = await frameText(page, frame);
      if (text.includes(`${PREFIX}-F1`) && text.includes(`${PREFIX}-F2`)) break;
      if (Date.now() > deadline2) {
        throw new Error(`Fixture-Zeilen F1/F2 nicht im Report-Grid (Total ${reported}, SOQL ${soql})`);
      }
      await page.waitForTimeout(3000);
    }
    expect(text, 'F1 (Gate-true, erteilt) muss im Report stehen').toContain(`${PREFIX}-F1`);
    expect(text, 'F2 (Gate-true, erteilt, Owner Meerwais) muss im Report stehen').toContain(`${PREFIX}-F2`);
    expect(text, 'F3 (Gate-false) darf NICHT im Report stehen').not.toContain(`${PREFIX}-F3`);
    expect(text, 'F4 (widerrufen) darf NICHT im Report stehen').not.toContain(`${PREFIX}-F4`);

    // Owner-Gruppierung (CONTACT_OWNER): Gruppenzeilen mit Owner-Name + (1) — Haus 477.
    // Frame bei jeder Runde neu aufloesen und bis beide Owner-Namen in den Zeilen
    // stehen pollen (Transienten eines neu erstellten iframes nicht falsifizieren).
    let rowText = '';
    let n = 0;
    const rowDeadline = Date.now() + 60000;
    for (;;) {
      rowText = '';
      const fr = freshFrame(page, frame);
      const rows = fr.locator('table tbody tr');
      n = await rows.count();
      for (let i = 0; i < n; i++) {
        try {
          rowText += (await rows.nth(i).ariaSnapshot()).replace(/\s+/g, ' ') + '\n';
        } catch { /* transienter Frame-Zustand — naechste Pollrunde */ }
      }
      if ((rowText.includes(cliName) && rowText.includes(mwName)) || Date.now() > rowDeadline) break;
      await page.waitForTimeout(3000);
    }
    expect(n, 'Grid-Zeilen gerendert').toBeGreaterThan(0);
    const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    expect(rowText, `Gruppe fuer CLI-Owner ${cliName}`).toContain(cliName);
    expect(rowText, `Gruppe fuer Owner ${mwName} (Org-Scope)`).toContain(mwName);
    expect(rowText, 'Gruppenzaehler CLI-Owner = 1').toMatch(new RegExp(`${esc(cliName)}\\(1\\)`));
    expect(rowText, 'Gruppenzaehler Meerwais = 1 (beweist Org-Scope, kein My-Contacts-Filter)').toMatch(new RegExp(`${esc(mwName)}\\(1\\)`));
  });

  test('AC3 Live: Produktions-Batch kippt altes erteilt-Fixture auf abgelaufen (Automatisch-Log)', async () => {
    const oldDate = iso(minusMonthsUTC(new Date(), 25)); // > 24 Monate, Vergangenheit
    const id = createContact(`${PREFIX}-F5`, 'Einwilligung_erteilt', oldDate, 'Telefonat');

    const before = soqlRecords(
      `SELECT MarketingConsentStatus__c, MarketingConsent_Expiring_30D__c FROM Contact WHERE Id = '${id}'`
    )[0];
    expect(before.MarketingConsentStatus__c, 'F5 startet als erteilt').toBe('Einwilligung_erteilt');
    expect(before.MarketingConsent_Expiring_30D__c, 'F5 ist schon abgelaufen -> Gate false, ausserhalb des AC7-Fensters').toBe(false);

    // Produktions-Batch synchron ausfuehren (execute(SchedulableContext) ignoriert das Argument;
    // der Scheduler ruft denselben Einstieg auf). Runner-User braucht System-PS — CLI-User hat sie.
    const apexFile = '.e2e-run/logs/ac3-batch-531.apex';
    mkdirSync('.e2e-run/logs', { recursive: true });
    writeFileSync(apexFile, 'new MarketingConsentExpiryBatch().execute(null);\n');
    try {
      sf(`apex run -o ${ORG} --file ${apexFile} --json`);
    } catch (e: any) {
      throw new Error(`Batch-Run fehlgeschlagen: ${String(e).slice(0, 500)}`);
    }

    const after = soqlRecords(
      `SELECT MarketingConsentStatus__c FROM Contact WHERE Id = '${id}'`
    )[0];
    expect(after.MarketingConsentStatus__c, 'F5 muss nach Batch-Run abgelaufen sein').toBe('Einwilligung_abgelaufen');

    const autoLogs = soqlRecords(
      `SELECT Old_Status__c, New_Status__c, Change_Type__c FROM MarketingConsentLog__c ` +
      `WHERE Contact__c = '${id}' AND Change_Type__c = 'Automatisch'`
    );
    expect(autoLogs.length, 'genau eine Automatisch-Audit-Zeile fuer den Batch-Wechsel').toBe(1);
    expect(autoLogs[0].Old_Status__c, 'Alt-Status geloggt').toBe('Einwilligung_erteilt');
    expect(autoLogs[0].New_Status__c, 'Neu-Status geloggt').toBe('Einwilligung_abgelaufen');
  });
});