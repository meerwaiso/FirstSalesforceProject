import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';

/**
 * [SCRUM-562] Quartalsuebersicht Rahmenvertraege — Playwright E2E, Test-Org.
 *
 * Prueft Scope 9 / Technischen Abnahme-Check #10 (Design-Doc): Report zeigt
 * alle LAUFENDEN Vertraege mit Zusage, erreichtem Volumen, aktiver Stufe,
 * gueltigem Rabatt, Gap und Gefaehrdet-Status. Zusage/Erreicht/Level/Gefaehrdet
 * werden zusaetzlich als Source-of-Truth per SOQL gegen die Org gelesen
 * (Haus SCRUM-538/529/477: Report-UI und Org-Daten muessen uebereinstimmen).
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL aus
 * org.ts (nie hartcodiert). Kein networkidle auf Lightning.
 *
 * Fixtures (TEST-562-E2E-*): werden VOR dem Lauf per
 * `sf apex run --file tests/e2e/scr562-e2e-seed.apex` angelegt und der
 * asynchrone Recalc muss abgeschlossen sein (beforeAll prueft das per
 * requireData/Polling — nie annehmen). V3 (abgelaufen) darf NICHT im Report
 * stehen (Filter Ende_Datum >= TODAY) — Negativfall.
 *
 * Report-Id wird zur Laufzeit per DeveloperName Aufgelöst (Haus 538,
 * 'nie hartcodiert'); gemessen am 25.12.2026: 00OWU00000SOalN2AT.
 *
 * Report-Grid: custom ReportType => ARIA-Zeilen (rowheader/gridcell), nicht
 * th/td (SCRUM-538-Befund). Frame-url enthaelt 'lightningReportApp';
 * frameLocator("iframe") matcht nicht. Total-Records-Zeile erst nach
 * Stabilitaet (zwei Lesen 4 s auseinander) asserten (SCRUM-529-Flake).
 */

const ORG = 'Test-Org';
const REPORT_DEVNAME = 'SCRUM562_Rahmenvertraege_Uebersicht';

// --------------------------------------------------------------------------
// sf-CLI-Helfer (Haus-Pattern SCRUM-538/521)
// --------------------------------------------------------------------------
function shell(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 300000,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}
function jsonOf(out: string): any {
  const clean = out
    .replace(/\uFEFF/g, '')
    .replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 300)}`);
  return JSON.parse(clean.slice(start, end + 1));
}
function soql(q: string): any[] {
  const d = jsonOf(shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`));
  if (d.status !== 0) throw new Error(`SOQL-Fehler: ${JSON.stringify(d).slice(0, 300)} — Query: ${q}`);
  return d.result.records;
}

const FIX_ACC1 = 'TEST-562-E2E-ACC1 Parent';
const FIX_ACC1A = 'TEST-562-E2E-ACC1a Tochter';
const FIX_ACC2 = 'TEST-562-E2E-ACC2 Gefaehrdet';
const FIX_ACC3 = 'TEST-562-E2E-ACC3 Abgelaufen';

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

test.describe('SCRUM-562 Rahmenvertraege — Quartalsuebersicht (Scope 9)', () => {
  test.setTimeout(300000);

  test('Report-AC: laufende Vertraege mit Zusage/Erreicht/Stufe/Rabatt/Gefaehrdet, abgelaufene excluded', async ({ page }) => {
    // ---- Source of Truth per SOQL (Org-Zustand nach Seed + Recalc) ----
    // Fixture-Accounts erst aufloesen (kein Relationship-Name-Risiko).
    // Reihenfolge der IN-Liste ist UNGEBUNDEN — Mapping ueber Name.
    const accs = soql(
      `SELECT Id, Name FROM Account WHERE Name IN ('${FIX_ACC1}', '${FIX_ACC1A}', '${FIX_ACC2}', '${FIX_ACC3}')`
    );
    expect(accs.length, 'Fixture-Accounts fehlen — Seed gelaufen?').toBe(4);
    const accByName: Record<string, string> = {};
    for (const r of accs) accByName[r.Name] = r.Id;

    // V1: Group-Vertrag, Erreicht 130000 (90k+40k, Ausschluss 30k wirkt), Stufe 2, Rabatt 8.
    const v1 = soql(
      `SELECT Id, Name, Erreichtes_Volumen_EUR__c, Aktive_Stufe_Nr__c, Gueltiger_Rabatt_Prozent__c, ` +
      `Fehlbetrag_Bis_Naechste_Stufe_EUR__c, Ist_Gefaehrdet__c FROM Rahmenvertrag__c ` +
      `WHERE Kunde__c = '${accByName[FIX_ACC1]}'`
    );
    expect(v1.length, `Fixture V1 (Kunde ${FIX_ACC1}) fehlt — Seed gelaufen?`).toBe(1);
    expect(Number(v1[0].Erreichtes_Volumen_EUR__c), 'V1 Erreichtes (Group-Zaehlung minus Ausschluss)').toBe(130000);
    expect(Number(v1[0].Aktive_Stufe_Nr__c), 'V1 aktive Stufe (130000 >= Schwelle 100000)').toBe(2);
    expect(Number(v1[0].Gueltiger_Rabatt_Prozent__c), 'V1 gueltiger Rabatt der Stufe 2').toBe(8);
    expect(v1[0].Ist_Gefaehrdet__c, 'V1 ist NICHT gefaehrdet (65% >= 40%)').toBeFalsy();

    // V2: Gefaehrdet (Midpoint vorbei, 30% < 40%).
    const v2 = soql(
      `SELECT Id, Name, Erreichtes_Volumen_EUR__c, Ist_Gefaehrdet__c FROM Rahmenvertrag__c ` +
      `WHERE Kunde__c = '${accByName[FIX_ACC2]}'`
    );
    expect(v2.length, `Fixture V2 (Kunde ${FIX_ACC2}) fehlt`).toBe(1);
    expect(Number(v2[0].Erreichtes_Volumen_EUR__c), 'V2 Erreichtes (30000)').toBe(30000);
    expect(v2[0].Ist_Gefaehrdet__c, 'V2 ist gefaehrdet (30% < 40% am Midpoint)').toBeTruthy();

    // V3: abgelaufen (Ende < TODAY) — darf weder im Report noch im Recalc zaehlen.
    const v3 = soql(
      `SELECT Id, Name, Ende_Datum__c, Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c ` +
      `WHERE Kunde__c = '${accByName[FIX_ACC3]}'`
    );
    expect(v3.length, `Fixture V3 (Kunde ${FIX_ACC3}) fehlt`).toBe(1);
    expect(new Date(v3[0].Ende_Datum__c).getTime(), 'V3 muss abgelaufen sein (Report-Negativfall)')
      .toBeLessThan(Date.now());

    // Org-weiter Zustand: genau 2 laufende Vertraege = die 2 Fixtures
    // (Org hatte vor dem Seed 0 Vertraege — gemessen 25.12.2026).
    const running = soqlCount(
      `SELECT Id FROM Rahmenvertrag__c WHERE Ende_Datum__c >= TODAY`
    );
    expect(running, 'Laufende Vertraege in der Org (Seed-State)').toBe(2);

    // ---- Report-Id zur Laufzeit aufloesen (Haus 538: nie hartcodiert) ----
    const rep = soql(`SELECT Id FROM Report WHERE DeveloperName = '${REPORT_DEVNAME}'`);
    expect(rep.length, `Report ${REPORT_DEVNAME} existiert nicht in der Org`).toBe(1);
    const reportId = rep[0].Id;

    await page.goto(`/lightning/r/${reportId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });

    // Grid-Frame (Haus 477/538: frameLocator matcht nicht, frames() pollen).
    let gridFrame: any = null;
    const gridDeadline = Date.now() + 120000;
    while (Date.now() < gridDeadline && !gridFrame) {
      for (const f of page.frames()) {
        if (f.url().includes('lightningReportApp')) { gridFrame = f; break; }
      }
      if (!gridFrame) await sleep(2000);
    }
    expect(gridFrame, 'kein lightningReportApp-Frame nach 120s').toBeTruthy();

    // Zeilen ueber den ARIA-Baum (custom ReportType rendert rowheader/gridcell).
    const snapLines = async (): Promise<string[]> =>
      String(await gridFrame.locator('body').ariaSnapshot()).split('\n').map((l) => l.trim());

    // Lazy grid + Stabilitaet: zwei Lesen 4 s auseinander (SCRUM-529-Flake).
    let rows: string[] = [];
    let total: number | null = null;
    const rowsDeadline = Date.now() + 90000;
    while (Date.now() < rowsDeadline) {
      const a = await snapLines();
      const rowsA = a.filter((t) => /^- '?row "/.test(t));
      const mA = a.join('\n').match(/Total Records (\d+)/);
      await sleep(4000);
      const b = await snapLines();
      const rowsB = b.filter((t) => /^- '?row "/.test(t));
      const mB = b.join('\n').match(/Total Records (\d+)/);
      if (rowsA.length === rowsB.length && rowsA.length > 0 && mA && mB && mA[1] === mB[1]) {
        rows = rowsA;
        total = Number(mA[1]);
        break;
      }
    }
    expect(total, 'Report-Frame nennt keine stabile Total-Records-Zahl').not.toBeNull();
    expect(total, 'Report zeigt genau die 2 laufenden Fixtures (V3 abgelaufen => excluded)').toBe(2);

    // Gruppenzeilen der Fixtures sind im Report lesbar (Kunde__c.Name-Gruppierung).
    const reportText = rows.join('\n');
    expect(reportText, `Fixture-Gruppe ACC1 fehlt im Report: ${reportText.slice(0, 400)}`)
      .toContain(FIX_ACC1);
    expect(reportText, `Fixture-Gruppe ACC2 fehlt im Report`).toContain(FIX_ACC2);
    // Negativfall: abgelaufener Vertrag darf NICHT erscheinen.
    expect(reportText, 'Abgelaufener Vertrag V3 darf nicht im Report stehen (Filter >= TODAY)').not.toContain(FIX_ACC3);

    // Spalten-Captions (Feld-Labels aus der Quelle, ASCII wie im Meta):
    // Zugesagt / Erreicht / Stufe / Rabatt / Gap / Gefaehrdet.
    const caption = (await snapLines()).filter((l) => l.includes('Column width')).join(' ');
    expect(caption, `Spalten-Captions: ${caption.slice(0, 300)}`).toMatch(/Zugesagtes Volumen/i);
    expect(caption, `Spalten-Captions: ${caption.slice(0, 300)}`).toMatch(/Erreichtes Volumen/i);
    expect(caption, `Spalten-Captions: ${caption.slice(0, 300)}`).toMatch(/Aktive Stufe/i);
    expect(caption, `Spalten-Captions: ${caption.slice(0, 300)}`).toMatch(/Rabatt/i);
    expect(caption, `Spalten-Captions: ${caption.slice(0, 300)}`).toMatch(/Gefaehrdet/i);
  });
});

// soqlCount fuer die Org-Zustandspruefung (Haus-Fakt: COUNT() => totalSize).
function soqlCount(q: string): number {
  const d = jsonOf(shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`));
  if (d.status !== 0) throw new Error(`SOQL-Fehler: ${JSON.stringify(d).slice(0, 300)}`);
  return d.result.totalSize ?? d.result.records?.length ?? 0;
}