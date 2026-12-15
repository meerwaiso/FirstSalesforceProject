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
 *
 * AC7-DATEN (Zeilen/Gruppierung mit Live-Daten) sind aktuell NICHT AUSFUEHRBAR:
 *  - Test-Org DataStorageMB = Max 5 / Remaining 0 (gemessen 2026-12-15 via
 *    /services/data/v62.0/limits); INSERT org-weit blockiert
 *    (STORAGE_LIMIT_EXCEEDED auf Contact UND Account — zweite Route reproduziert)
 *    und der Audit-Trigger verlangt je Statuswechsel einen Log-INSERT,
 *    auch UPDATE-basiertes Seeden bleibt blockiert. Daten-Nachweis folgt,
 *    sobald Storage gesaeubert ist (siehe Notizen + Deckungstabelle im Ticket).
 *
 * Locator-Quelle: Einmal-Probe 2026-12-15 (ariaSnapshot des Details-Tabs;
 * Report-Frame lightningReportApp). Die Org hat KEINE Contact-FlexiPage →
 * der Details-Tab rendert das Classic-Layout (Haus 4b).
 */
import { test, expect, Page, Frame } from '@playwright/test';
import { execSync } from 'child_process';

const ORG = 'devops-agent@cline.test';
const REPORT_ID = '00OWU00000SFnRh2AL'; // Marketing_Konsent_Ablauf_30_Tage (Test-Org)

function sfJson(args: string): any {
  const raw = execSync(`FORCE_COLOR=0 NO_COLOR=1 sf ${args}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}
function soqlCount(q: string): number {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.totalSize;
}
function soqlRecords(q: string): any[] {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.records;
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

test.describe('SCRUM-531 Marketing Consent', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (House 477/506/529)
  test.setTimeout(240000);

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
      text = await frame.evaluate(() => document.body.innerText);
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

  test('AC7 Daten: Zeilen + Owner-Gruppierung mit Live-Daten', async () => {
    test.skip(
      true,
      'BLOCKED (Org-Storage, kein Feature-Defekt): Test-Org DataStorageMB Max=5 Remaining=0 ' +
      '(gemessen 2026-12-15 via /limits); INSERT org-weit STORAGE_LIMIT_EXCEEDED ' +
      '(Contact + Account, zwei Routen); Audit-Trigger verlangt je Statuswechsel einen ' +
      'Log-INSERT, auch UPDATE-Seeden ist damit blockiert. Fixture-Plan (F1-F4, Daten im ' +
      'Notiz file docs/SCRUM-531-notizen-tester.md) liegt bereit; Ausfuehrung sobald Storage frei.'
    );
  });
});