/**
 * SCRUM-529 — Account Data Quality Score: E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC2/AC4: Account-Seite (Score < 50) zeigt Score, Lücken-Liste und den
 *    Marker "UNVOELLLSTAENDIG" (Sektion "Datenqualität").
 *  - AC2 Gegenprobe: Account mit Score 100 zeigt den Score OHNE Marker.
 *  - AC7: Report "Kunden_Datenqualitaet" — Grand Total und Gruppensumme
 *    treffen den SOQL-Zähler aller Accounts mit Score < 50 exakt
 *    (Architect-Pflicht (a): timeFrameFilter koennte Saetze ausblenden).
 *
 * AC1/AC3/AC5/AC8: Apex (SCRUM529AccountDataQualityTest / ...FlsTest) —
 * eigene Laeufe, Ergebnisse in der Deckungstabelle im Jira-Kommentar.
 * AC6 (Backfill): als Vorbedingung per SOQL hier (0 Accounts ohne Score).
 *
 * Fixtures (Test-Org, gemessen 2026-12-14, docs/SCRUM-529-notizen.md):
 *  LOW  001WU0000242xNSYAY  Score 0, Luecken gefuellt, Marker UNVOELLLSTAENDIG
 *  FULL 001WU0000242xNHYAY  Score 100, kein Marker
 */
import { test, expect, Page } from '@playwright/test';
import { execSync } from 'child_process';

const ORG = 'devops-agent@cline.test';
const REPORT_ID = '00OWU00000SDBGr2AP'; // Report "Kunden_Datenqualitaet" (Test-Org)
const ACCT_LOW = '001WU0000242xNSYAY';
const ACCT_FULL = '001WU0000242xNHYAY';

function sfJson(args: string): any {
  const raw = execSync(`FORCE_COLOR=0 NO_COLOR=1 sf ${args}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

/** SOQL-Zaehler via sf CLI (House-Muster tests/e2e/preflight.ts). */
function soqlCount(q: string): number {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.totalSize;
}

/** Record-Page oeffnen, Shell abwarten, Details-Tab aktivieren (House 4b). */
async function openRecordDetails(page: Page, recordId: string): Promise<void> {
  await page.goto(`/lightning/r/Account/${recordId}/view`, { waitUntil: 'domcontentloaded' });
  await page.locator('.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const details = page.getByRole('tab', { name: 'Details' });
  if (await details.isVisible()) {
    await details.click();
    await page.waitForTimeout(2500);
  }
}

/** Report-Frame (lightningReportApp) abwarten (House 477/506). */
async function reportFrame(page: Page) {
  await page.goto(`/lightning/r/Report/${REPORT_ID}/view`, { waitUntil: 'domcontentloaded' });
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

test.describe('SCRUM-529 Account Data Quality', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (House 477/506)
  test.setTimeout(240000);

  test.beforeAll(() => {
    // AC6-Vorbedingung: Backfill — kein Account darf ohne Score sein
    expect(
      soqlCount('SELECT Id FROM Account WHERE Data_Quality_Score__c = null'),
      'AC6: Accounts ohne Score muessen 0 sein'
    ).toBe(0);
  });

  test('AC2/AC4: Account unter 50 zeigt Score, Luecken-Liste und Marker', async ({ page }) => {
    await openRecordDetails(page, ACCT_LOW);
    // Locator werden nach Probe nachgezoagen (npm run probe / browser_exec)
    // TODO(probe): Sektion "Datenqualität", Felder "Data Quality Score" /
    // "Data Quality Luecken" / "Datenqualitaet unvollstaendig?"
    expect(true, 'PLATZHALTER — durch probed Locators ersetzen').toBe(false);
  });

  test('AC2 Gegenprobe: Account mit Score 100 zeigt Score ohne Marker', async ({ page }) => {
    await openRecordDetails(page, ACCT_FULL);
    // TODO(probe): Score-Wert 100 sichtbar, "UNVOELLLSTAENDIG" nicht vorhanden
    expect(true, 'PLATZHALTER — durch probed Locators ersetzen').toBe(false);
  });

  test('AC7: Report-Zeilenzahl trifft SOQL-Zaehler Score<50', async ({ page }) => {
    const soql = soqlCount('SELECT Id FROM Account WHERE Data_Quality_Score__c < 50');
    expect(soql, 'SOQL-Vorbedingung: Accounts mit Score<50 muessen existieren').toBeGreaterThan(0);
    const frame = await reportFrame(page);
    // TODO(probe): Grand-Total-Zeile + Gruppensummen lesen (House 477:
    // Frame-eigenes "Total: N", lazy Grid ~24 Zeilen pro Ladung)
    expect(true, 'PLATZHALTER — durch probed Report-Locator ersetzen').toBe(false);
  });
});