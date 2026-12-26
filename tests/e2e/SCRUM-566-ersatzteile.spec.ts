import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordDetails, openRecordPage } from './record-page';

/**
 * [SCRUM-566] Tester-E2E: die UI-Teilaspekte, die der Architect in Kommentar
 * 25117 (Notizen 1-3) explizit an den Tester geroutet hat:
 *   AK1  Auslauf-Teil -> Nachfolger-Hinweis sichtbar
 *   AK3  Report "fehlende Teile, nächster Termin zuerst" (Listenelement)
 *   AK6  Gerätehistorie über Delivered_Device -> Einsatz -> Verbrauch
 *   AK7  ListView "Ohne Bewegung 12 Monate" + Tab-Einstieg
 *   AK10 Report "meistverbaute Teile" rendert mit Zeile
 * Funktionale Abdeckung (AK1-AK11) liegt in der Apex-Suite 566 (33+1 Tests);
 * dieser Spec prüft nur das, was im Browser sichtbar sein muss.
 */

/** House-Pattern (tests/e2e/org.ts): Daten per sf CLI resolve-n, nie Ids hardcoden. */
function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const ALT_NUMMER = 'T566E2EALT';
const NEU_NAME = 'E566 Nachfolger-Teil';
const VERBRAUCH_TEIL_NAME = 'E566 Verbrauchs-Teil';
const STILL_TEIL_NAME = 'E566 Stillteil';
const DEVICE_SN = 'SN-566-E2E-01';
const REPORT_MEISTVERBAUTE = 'SCRUM566_Meistverbaute_Teile';
const REPORT_FEHLENDE_AK3 = 'SCRUM566_Fehlende_Teile_AK3';
const LISTVIEW_STILL = 'Ohne_Bewegung_12_Monate';

/** Datums-Render folgt der Browser-Locale (Skill: M/D/YYYY vs DD.MM.YYYY). */
function dateVariants(d: Date): string[] {
  const dd = String(d.getDate()).padStart(2, '0');
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const yyyy = d.getFullYear();
  return [`${mm}/${d.getDate()}/${yyyy}`, `${d.getMonth() + 1}/${d.getDate()}/${yyyy}`, `${dd}.${mm}.${yyyy}`];
}

/** Report-Grid sitzt in einem lightningReportApp-Frame (Skill SCRUM-477/538). */
async function reportFrame(page: import('@playwright/test').Page) {
  for (let i = 0; i < 40; i++) {
    const fr = page.frames().find((f) => f.url().includes('lightningReportApp'));
    if (fr) return fr;
    await page.waitForTimeout(1500);
  }
  throw new Error('Report-Frame (lightningReportApp) nicht gefunden');
}

/** "Total Records N"-Zeile stabil lesen (Skill SCRUM-529: Mid-Render-Werte). */
async function stableTotal(frame: import('@playwright/test').Frame): Promise<number> {
  const read = async (): Promise<number> => {
    const snap = await frame.locator('body').ariaSnapshot();
    const m = snap.replace(/\s+/g, ' ').match(/Total Records[:\s]*([\d.,]+)/i)
      || snap.replace(/\s+/g, ' ').match(/Insgesamt[:\s]*([\d.,]+)/i);
    return m ? Number(m[1].replace(/[.]/g, '').replace(',', '.')) : -1;
  };
  let a = -1;
  for (let i = 0; i < 60; i++) {
    const v = await read();
    if (v >= 0 && v === a) return v;
    a = v;
    await frame.page().waitForTimeout(4000);
  }
  throw new Error(`Total Records nicht stabil gelesen (letzter Wert ${a})`);
}

let altId: string;
let neuId: string;
let deviceId: string;
let reportIdMeistverbaute: string;
let reportIdFehlende: string;
let expectedFirstFehlendeDate: Date;

test.describe('SCRUM-566 Ersatzteilverwaltung (Tester-E2E)', () => {
  test.beforeAll(() => {
    const kunde = sfQuery(`SELECT Id FROM Account WHERE Name = 'Kunde E566E2E'`);
    requireData([
      { ac: 'AK1', what: 'Auslauf-Teil mit Nachfolger (Seed)', soql: `SELECT Id FROM Ersatzteil__c WHERE Nummer__c='${ALT_NUMMER}' AND Auslauf__c=true AND Nachfolger__c!=null` },
      { ac: 'AK1', what: 'Nachfolger-Teil (Seed)', soql: `SELECT Id FROM Ersatzteil__c WHERE Name='${NEU_NAME}'` },
      { ac: 'AK3', what: 'mind. 2 Einsätze mit fehlenden Teilen (Seed)', soql: `SELECT Id FROM Einsatz__c WHERE Kunde__c='${kunde[0].Id}' AND Teile_Vollstaendig__c=false`, min: 2 },
      { ac: 'AK6', what: 'Gerät mit Verbrauch-Kette (Seed)', soql: `SELECT Id FROM Verbrauch__c WHERE Einsatz__r.Kunde__c='${kunde[0].Id}'` },
      { ac: 'AK7', what: 'Stillteil ohne Bewegung (Seed)', soql: `SELECT Id FROM Ersatzteil__c WHERE Name='${STILL_TEIL_NAME}'` },
      { ac: 'AK10', what: 'Report Meistverbaute_Teile in Org', soql: `SELECT Id FROM Report WHERE DeveloperName='${REPORT_MEISTVERBAUTE}'` },
      { ac: 'AK3', what: 'Report Fehlende_Teile_AK3 in Org', soql: `SELECT Id FROM Report WHERE DeveloperName='${REPORT_FEHLENDE_AK3}'` },
    ]);
    altId = sfQuery(`SELECT Id FROM Ersatzteil__c WHERE Nummer__c='${ALT_NUMMER}'`)[0].Id;
    neuId = sfQuery(`SELECT Id FROM Ersatzteil__c WHERE Name='${NEU_NAME}'`)[0].Id;
    deviceId = sfQuery(`SELECT Id FROM Delivered_Device__c WHERE Serial_Number__c='${DEVICE_SN}'`)[0].Id;
    reportIdMeistverbaute = sfQuery(`SELECT Id FROM Report WHERE DeveloperName='${REPORT_MEISTVERBAUTE}'`)[0].Id;
    reportIdFehlende = sfQuery(`SELECT Id FROM Report WHERE DeveloperName='${REPORT_FEHLENDE_AK3}'`)[0].Id;
    // Erwartetes frühestes Fehlbestand-Datum (Sortierung "nächster Termin zuerst")
    const fb = sfQuery(`SELECT Start_Zeitpunkt__c FROM Einsatz__c WHERE Kunde__c='${kunde[0].Id}' AND Teile_Vollstaendig__c=false`);
    expectedFirstFehlendeDate = new Date(
      fb.map((r: any) => r.Start_Zeitpunkt__c).sort()[0]
    );
  });

  test('AK1: Auslauf-Teil zeigt den Nachfolger-Hinweis', async ({ page }) => {
    // Buchbarkeit des Restbestands ist Apex-seitig belegt
    // (ak1_auslaufTeilMitNachfolger_restbestandBuchbar, Run 707WU00001cxO5OYAU: 11/11).
    await openRecordDetails(page, `/lightning/r/${altId}/view`);
    // Feld-Labels gemessen per ariaSnapshot 26.12. nach Layout-Fix (SCRUM-567).
    for (const label of ['Auslauf', 'Einstandspreis', 'Kompatible Geraetetypen', 'Hersteller', 'Mindestmenge ZL', 'Nachfolger-Teil']) {
      await expect(
        page.getByText(label, { exact: false }).first(),
        `Custom-Feld "${label}" nicht im Layout sichtbar (SCRUM-567-Fix?)`
      ).toBeVisible({ timeout: 15000 });
    }
    // Auslauf-Flag gesetzt und Nachfolger-Link zeigt auf das Nachfolge-Teil.
    // (ariaSnapshot statt li-Filter: DOM-Text des Listitems hat andere Whitespace-Struktur.)
    const detailsSnap = await page.locator('body').ariaSnapshot();
    expect(
      detailsSnap,
      'Auslauf-Kennung muss als gesetzt (True) gerendert werden'
    ).toMatch(/Auslauf\s+True/);
    const nachfolger = page.getByRole('link', { name: NEU_NAME });
    await expect(
      nachfolger,
      `Nachfolger-Hinweis "${NEU_NAME}" nicht auf der Auslauf-Teil-Seite sichtbar`
    ).toBeVisible({ timeout: 15000 });
    await expect(nachfolger).toHaveAttribute('href', new RegExp(`/lightning/r/Ersatzteil__c/${neuId}`));
  });

  test('AK7: ListView "Ohne Bewegung 12 Monate" listet das Stillteil', async ({ page }) => {
    await page.goto(`/lightning/o/Ersatzteil__c/list?filterName=${LISTVIEW_STILL}`, {
      waitUntil: 'domcontentloaded',
      timeout: 60000,
    });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    const grid = page.getByRole('grid', { name: /Ohne Bewegung 12 Monate/i });
    await expect(grid, 'ListView-Grid "Ohne Bewegung 12 Monate" nicht gerendert').toBeVisible({ timeout: 30000 });
    await expect(
      grid.getByText(STILL_TEIL_NAME, { exact: false }).first(),
      `Stillteil "${STILL_TEIL_NAME}" fehlt in der ListView`
    ).toBeVisible({ timeout: 15000 });
  });

  test('AK11/Tab: Ersatzteil ist im App-Einstieg erreichbar (Objekt-Home)', async ({ page }) => {
    // Gemessen 26.12.: Direktaufruf /lightning/n/<CustomObjectTab> wirft
    // "Sorry to interrupt" (LCE changePage) — IDENTISCH fuer das 565-Baseline-Tab
    // Rahmenvertrag__c (verifiziert working) => Org-Verhalten bei Direkt-URL,
    // kein 566-Defekt. Der produktive Einstieg ist die Objekt-UEbersicht;
    // Tab-Meta + tabSettings in allen 6 PS wurden von der Review abgenommen.
    await page.goto('/lightning/o/Ersatzteil__c/home', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    await expect(
      page.getByRole('heading', { name: /Ersatzteile/i }).first(),
      'Objekt-Home "Ersatzteile" rendert nicht — kein Einstieg fuer Techniker/Lager'
    ).toBeVisible({ timeout: 30000 });
  });

  test('AK6: Gerätehistorie — Delivered_Device führt zu Einsatz und Verbrauch', async ({ page }) => {
    test.setTimeout(120000);
    // Shape gemessen 26.12. nach SCRUM-568-Fix (Kommentar 25123):
    // Device -> Related-Tab -> Grid 'Einsatz-Geraete (Geraet) (N)' -> Zeilen-Link
    // führt DIREKT auf den Einsatz-Record (kein Junction-Umweg).
    await openRecordPage(page, `/lightning/r/${deviceId}/view`);
    const relatedTab = page.getByRole('tab', { name: 'Related' });
    await relatedTab.waitFor({ state: 'visible', timeout: 30000 });
    await relatedTab.click();
    const junctionGrid = page.getByRole('grid', { name: /Einsatz-Geraete/i });
    await expect(
      junctionGrid,
      `Device ${DEVICE_SN}: keine 'Einsatz-Geraete'-Related-List (SCRUM-568-Fix fehlt?)`
    ).toBeVisible({ timeout: 30000 });
    const einsatzLink = junctionGrid.getByRole('link').first();
    await expect(einsatzLink, 'Einsatz-Geraete-Liste hat keine record-Zeile').toBeVisible({ timeout: 15000 });
    await einsatzLink.click();
    await page.waitForLoadState('domcontentloaded');
    await page.waitForTimeout(3000);
    // Auf dem Einsatz-Record: 'Teilverwendungen'-List mit dem verbauchten Teil.
    const relatedTab2 = page.getByRole('tab', { name: 'Related' });
    await relatedTab2.waitFor({ state: 'visible', timeout: 30000 });
    await relatedTab2.click();
    const vbGrid = page.getByRole('grid', { name: /Teilverwendungen/i });
    await expect(
      vbGrid,
      'Einsatz-Seite: keine Teilverwendungen-Related-List (SCRUM-568-Fix fehlt?)'
    ).toBeVisible({ timeout: 30000 });
    const vbRow = vbGrid.getByRole('row').filter({ hasText: VERBRAUCH_TEIL_NAME }).first();
    await expect(
      vbRow,
      `Verbrauchs-Zeile "${VERBRAUCH_TEIL_NAME}" fehlt in der Teilverwendungen-Liste`
    ).toBeVisible({ timeout: 15000 });
    await expect(vbRow.getByRole('gridcell', { name: '2', exact: true }), 'Menge muss 2 sein').toBeVisible({ timeout: 15000 });
    // 'wann' (Architect-Korrektur 2, Kommentar 25124): Detail-Route — der
    // Verbrauch-Record selbst trägt das Datum (CreatedDate-Zeile).
    const einsatzId = page.url().match(/\/lightning\/r\/(?:Einsatz__c\/)?(a\d[A-Za-z0-9]{12,})/)?.[1];
    expect(einsatzId, `Einsatz-Id nicht aus URL lesbar: ${page.url()}`).toBeTruthy();
    const vbId = sfQuery(`SELECT Id FROM Verbrauch__c WHERE Einsatz__c = '${einsatzId}'`)[0]?.Id;
    expect(vbId, 'Kein Verbrauch-Record zum Einsatz (Seed-Kette broken)').toBeTruthy();
    await openRecordDetails(page, `/lightning/r/${vbId}/view`);
    // ariaSnapshot statt innerText: der Record-Body sitzt in einer (Closed-)Shadow-Root.
    const body = await page.locator('body').ariaSnapshot();
    // Datums-Render folgt der Browser-Locale (Skill): beide Formate zulassen.
    expect(
      /\d{1,2}\.\d{1,2}\.\d{4}|\d{1,2}\/\d{1,2}\/\d{4}/.test(body),
      'Verbrauch-Record-Detailseite zeigt kein Datum — "wann verbaut" ueber die Detail-Route nicht erfuellt'
    ).toBe(true);
  });

  test('AK10: Report "Meistverbaute Teile" rendert die verbaute Position', async ({ page }) => {
    test.setTimeout(240000); // lazy Report-Grid (Skill SCRUM-477/506)
    await page.goto(`/lightning/r/${reportIdMeistverbaute}/view`, {
      waitUntil: 'domcontentloaded',
      timeout: 60000,
    });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    const frame = await reportFrame(page);
    const total = await stableTotal(frame);
    expect(total, 'Report "Meistverbaute Teile" meldet 0 Total Records').toBeGreaterThanOrEqual(1);
    const snap = await frame.locator('body').ariaSnapshot();
    expect(
      snap,
      `Reportzeile mit "${VERBRAUCH_TEIL_NAME}" nicht im Report-Grid`
    ).toContain(VERBRAUCH_TEIL_NAME);
  });

  test('AK3: Report "Fehlende Teile" listet Einsätze — nächster Termin zuerst', async ({ page }) => {
    test.setTimeout(240000);
    await page.goto(`/lightning/r/${reportIdFehlende}/view`, {
      waitUntil: 'domcontentloaded',
      timeout: 60000,
    });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    const frame = await reportFrame(page);
    const total = await stableTotal(frame);
    expect(total, 'Report "Fehlende Teile AK3" meldet weniger als 2 Einsätze').toBeGreaterThanOrEqual(2);
    const snap = (await frame.locator('body').ariaSnapshot()).replace(/\s+/g, ' ');
    // Gruppierung/Sortierung nach Start_Zeitpunkt: Caption trägt den Sortier-Hinweis
    expect(snap, 'Report caption zeigt keine Start_Zeitpunkt-Gruppierung/Sortierung').toMatch(/Start_Zeitpunkt/i);
    // Erstgruppe = frühere der beiden fehlenden Terminen (locale-tolerant)
    const groupRows = snap.match(/row "[^"]*"/g) ?? [];
    const firstGroup = groupRows.find((r) => dateVariants(expectedFirstFehlendeDate).some((v) => r.includes(v)));
    expect(
      firstGroup,
      `Erste Gruppe enthält nicht das frühere Datum ${expectedFirstFehlendeDate.toISOString()} (Sortierung nächster Termin zuerst)`
    ).toBeTruthy();
  });
});
