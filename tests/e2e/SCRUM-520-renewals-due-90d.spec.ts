import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

/**
 * SCRUM-520 AC5 — Manager-Liste "SCRUM520_Renewals_Due_90D".
 *
 * Der nightly Rebuilder ist noch NICHT als Scheduled Job registriert (Org-Schritt
 * für DevOps, im Design "Offene Punkte"), deshalb triggert die Spec
 * SCRUM520RenewalRebuilder.run() selbst per Anonymous Apex — derselbe Code-Pfad,
 * den der Scheduler nachts ausführen würde.
 *
 * Haus-Pattern: SCRUM-467-offer-validity.spec.ts (Report-Frame lightningReportApp,
 * Total-Records-Zeile, Datums-Tokens aus der Gruppierungsspalte in DOM-Reihenfolge).
 *
 * B4 (Architect + Developer, gemessen): Test-Org hat keine Rollenzuweisungen
 * (0 User mit UserRoleId, re-gemessen 2026-12-09) → Report-Scope "team"
 * degeneriert dort zur user-Sicht. Die Team-Aspektdes AC5 sind in der Test-Org
 * NICHT verifizierbar — das wird im Test-Report benannt, nicht als PASS behauptet.
 *
 * Architect-Hinweis aus dem PR-Review: die Report-Params enthalten probability>0,
 * der Rebuilder setzt Probability nicht. Ob die Zeilen trotzdem rendern, misst
 * diese Spec empirisch (Zeilen zählen, nicht nur Report öffnen).
 */

const TAG = 'TEST-SCRUM520';
const REPORT_DEVELOPER_NAME = 'SCRUM520_Renewals_Due_90D';

/* ------------------------- sf-CLI-Helfer (467-Haus) ------------------------- */

function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

function rawOut(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 120000,
    stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}

function soql(q: string): any[] {
  const doc = shellJson(rawOut(`sf data query -q "${q}" --target-org Test-Org --json`));
  return (doc.result && doc.result.records) || [];
}

/** SELECT COUNT() liefert die Zahl in result.totalSize, records ist LEER. */
function soqlCount(q: string): number {
  const doc = shellJson(rawOut(`sf data query -q "${q}" --target-org Test-Org --json`));
  return doc.result?.totalSize ?? -1;
}

function createRecord(type: string, fields: string): string {
  const doc = shellJson(
    rawOut(`sf data create record -s ${type} -v "${fields}" --target-org Test-Org --json`)
  );
  const id = doc?.result?.id ?? doc?.id;
  if (!id) throw new Error(`Create ${type} lieferte keine Id: ${JSON.stringify(doc).slice(0, 300)}`);
  return String(id);
}

function deleteRecord(type: string, id: string) {
  try {
    rawOut(`sf data delete record -s ${type} -i ${id} --target-org Test-Org --json`);
  } catch {
    /* best effort — afterAll darf nicht laufen, obwohl aufgeräumt wird */
  }
}

/* ----------------------------- Datumsanker -------------------------------- */
// Relativ zu TODAY, damit das 90-Tage-Gate nicht mit dem Kalender drifft
// (Haus-Regel SCRUM-4xx/5xx Report-Tests).
const TODAY = new Date();
function iso(off: number): string {
  const d = new Date(TODAY.getFullYear(), TODAY.getMonth(), TODAY.getDate() + off);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
/** "dd.mm.yyyy" oder "yyyy-mm-dd" → sortierbare Zahl yyyymmdd, sonst -1. */
function dateKey(token: string): number {
  const de = token.match(/(\d{2})\.(\d{2})\.(\d{4})/);
  if (de) return Number(de[3]) * 10000 + Number(de[2]) * 100 + Number(de[1]);
  const isoM = token.match(/(\d{4})-(\d{2})-(\d{2})/);
  if (isoM) return Number(isoM[1]) * 10000 + Number(isoM[2]) * 100 + Number(isoM[3]);
  return -1;
}
function isoToDe(v: string): string {
  const m = String(v ?? '').match(/(\d{4})-(\d{2})-(\d{2})/);
  return m ? `${m[3]}.${m[2]}.${m[1]}` : '';
}

/* ------------------------------ Fixtures ------------------------------------ */

type Fix = {
  tag: string;
  off: number;
  origId: string;
  acctId: string;
  renewalName: string;
  renewalId?: string;
  taskId?: string;
};
const FIXTURES: Fix[] = [];

/** Vorbedingungen aus beforeAll — für die Assertionen und den Report. */
let gateCountAfterSeed = -1;
const renewalProbabilities: string[] = [];

/** Der nightly-Mechanismus, getriggert wie der Scheduler es täte. */
function runRebuilder(): void {
  const apexFile = path.join(os.tmpdir(), `scr520-rebuild-${Date.now()}.apex`);
  fs.writeFileSync(apexFile, 'SCRUM520RenewalRebuilder.run();\n');
  try {
    rawOut(`sf apex run --file ${apexFile} --target-org Test-Org`);
  } finally {
    try { fs.unlinkSync(apexFile); } catch { /* egal */ }
  }
}

test.describe('[SCRUM-520] AC5 Renewals-Due-90D Manager-Liste (UI)', () => {
  test.setTimeout(240000);

  test.beforeAll(async () => {
    FIXTURES.length = 0;
    renewalProbabilities.length = 0;
    // Zwei Won-Deals mit Vertragsende +15/+45 Tage, im Besitz des Session-Users
    // (CLI-User). Probability bewusst NICHT gesetzt — genau wie die Output des
    // Rebuilders; ob die probability>0-Params die Zeilen verdecken, ist Messung.
    const spec: Array<[string, number, number]> = [
      ['R1', 15, 1000],
      ['R45', 45, 2000],
    ];
    for (const [tag, off, amount] of spec) {
      const acctId = createRecord('Account', `Name='${TAG}-${tag}'`);
      const origId = createRecord(
        'Opportunity',
        `Name='${TAG} ${tag}' StageName='Closed Won' CloseDate='${iso(off)}' ` +
          `Amount=${amount} AccountId='${acctId}' Contract_End_Date__c='${iso(off)}'`
      );
      FIXTURES.push({ tag, off, origId, acctId, renewalName: `Renewal: ${TAG} ${tag}` });
    }

    runRebuilder();

    // Org-Seite prüfen, BEVOR die UI läuft: ohne diese Vorbedingungen wäre ein
    // leeres Report nicht unterscheidbar zwischen "Daten fehlen" und "Report
    // verdeckt Zeilen" (Architect-Hinweis).
    const origIds = FIXTURES.map((f) => `'${f.origId}'`).join(',');
    const renewals = soql(
      `SELECT Id, Name, Probability, Contract_End_Date__c, Renewal_Source__c, Is_Renewal__c, ` +
        `Renewal_Due_90D__c FROM Opportunity WHERE Renewal_Source__c IN (${origIds})`
    );
    for (const f of FIXTURES) {
      const r = renewals.find((x: any) => x.Renewal_Source__c === f.origId);
      expect(r, `Rebuilder legte keine Renewal für ${f.tag} an`).toBeTruthy();
      f.renewalId = r.Id;
      expect(f.renewalName, `Renewal-Name weicht vom Haus-Muster ab: ${r.Name}`).toBe(r.Name);
      expect(r.Renewal_Due_90D__c, `Renewal ${f.tag} muss das 90D-Gate erfüllen`).toBe(true);
      renewalProbabilities.push(String(r.Probability));
    }
    const renewalIds = FIXTURES.map((f) => `'${f.renewalId}'`).join(',');
    const tasks = soql(`SELECT Id, WhatId, ActivityDate FROM Task WHERE WhatId IN (${renewalIds})`);
    for (const f of FIXTURES) {
      const t = tasks.find((x: any) => x.WhatId === f.renewalId);
      expect(t, `Rebuilder legte keinen Task für ${f.tag} an`).toBeTruthy();
      f.taskId = t.Id;
    }
    gateCountAfterSeed = soqlCount('SELECT COUNT() FROM Opportunity WHERE Renewal_Due_90D__c = true');
    expect(gateCountAfterSeed, 'Gate-Zeilen in der Org nach dem Seed').toBeGreaterThanOrEqual(2);
  });

  test('AC5: Report zeigt fällige Renewals, geordnet nach Vertragsende aufsteigend', async ({ page }) => {
    expect(gateCountAfterSeed, 'Vorbedingung: Gate-Zeilen in der Org').toBeGreaterThanOrEqual(2);

    const recs = soql(`SELECT Id FROM Report WHERE DeveloperName='${REPORT_DEVELOPER_NAME}'`);
    expect(recs.length, `Report ${REPORT_DEVELOPER_NAME} nicht in Test-Org deployed`).toBe(1);
    await page.goto(`/lightning/r/Report/${recs[0].Id}/view`, {
      waitUntil: 'domcontentloaded',
      timeout: 60000,
    });

    // 467-Haus: Frame enumerieren, url enthält lightningReportApp.
    let frame: any = null;
    const deadline = Date.now() + 60000;
    while (!frame) {
      frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
      if (!frame) {
        if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) not found');
        await page.waitForTimeout(1000);
      }
    }
    await frame.waitForLoadState('domcontentloaded').catch(() => {});
    await frame.waitForSelector('table', { state: 'attached', timeout: 90000 });
    await page.waitForTimeout(1500);

    // Total-Records-Zeile des Frames lesen (Grid ist lazy — nie rows.length gegen
    // die Org-Zahl asserten, immer die eigene Total-Zeile).
    const bodyText: string = await frame.locator('body').innerText().catch(() => '');
    const m =
      bodyText.match(/Total Records\s*(\d+)/) ??
      bodyText.match(/Total:\s*(\d+)/) ??
      bodyText.match(/Datensätze\s*(\d+)/i);
    expect(m, `"Total Records N" nicht im Report-Frame: ${bodyText.slice(0, 400)}`).toBeTruthy();
    const total = parseInt(m![1], 10);

    // Zeilen als Zell-Text (keine tbody in diesen Report-Tabellen — 467 gemessen).
    const rows: string[][] = await frame.evaluate(() => {
      const out: string[][] = [];
      document.querySelectorAll('table').forEach((t) => {
        t.querySelectorAll('tr').forEach((tr) => {
          const cells: string[] = [];
          tr.querySelectorAll('th,td').forEach((c) =>
            cells.push((c.textContent || '').replace(/\s+/g, ' ').trim())
          );
          if (cells.length > 0) out.push(cells);
        });
      });
      return out;
    });
    const rowText = rows.map((r) => r.join(' | ')).join('\n');

    // 1) Die Fixture-Zeilen müssen TATSÄCHLICH rendern (Architect: Zeilen zählen,
    //    nicht nur Report öffnen). Fehlen sie, während die Org-Seite Gate-Zeilen
    //    zählt, ist das der Report-Filter-Befund (probability>0).
    for (const f of FIXTURES) {
      expect(
        rowText.includes(f.renewalName),
        `Report rendert die Renewal-Zeile "${f.renewalName}" NICHT ` +
          `(Total Records=${total}, Gate-Zeilen in Org=${gateCountAfterSeed}, ` +
          `Probability der Renewals=[${renewalProbabilities.join(',')}])`
      ).toBe(true);
    }
    expect(total, 'Total Records muss mindestens die zwei Fixture-Renewals zählen').toBeGreaterThanOrEqual(FIXTURES.length);

    // 2) Sortierung: Gruppierungsspalte Contract_End_Date__c, Asc —
    //    +15-Tage-Datum vor +45-Tage-Datum, in DOM-Reihenfolge gelesen.
    const header = rows.find((r) => r.some((c) => /vertragsende|contract_end_date__c/i.test(c)));
    expect(
      header,
      `Report-Tabelle hat keine Gruppierungsspalte für das Vertragsende; Kopfzeilen: ${JSON.stringify(rows.slice(0, 2))}`
    ).toBeTruthy();
    const idx = header!.findIndex((c) => /vertragsende|contract_end_date__c/i.test(c));
    const tokens: number[] = [];
    for (const r of rows) {
      const cell = r[idx] ?? '';
      for (const t of cell.match(/\d{2}\.\d{2}\.\d{4}|\d{4}-\d{2}-\d{2}/g) ?? []) {
        const k = dateKey(t);
        if (k > 0) tokens.push(k);
      }
    }
    const de15 = dateKey(isoToDe(iso(15)));
    const de45 = dateKey(isoToDe(iso(45)));
    const i15 = tokens.indexOf(de15);
    const i45 = tokens.indexOf(de45);
    expect(i15, `Datum +15d (${iso(15)}) nicht in der Gruppierungsspalte; Tokens: ${JSON.stringify(tokens)}`).toBeGreaterThanOrEqual(0);
    expect(i45, `Datum +45d (${iso(45)}) nicht in der Gruppierungsspalte; Tokens: ${JSON.stringify(tokens)}`).toBeGreaterThanOrEqual(0);
    expect(i15, 'Gruppen müssen nach Vertragsende AUFsteigend stehen (+15d vor +45d)').toBeLessThan(i45);

    test.info().annotations.push({
      type: 'observed',
      description:
        `Total Records=${total}; beide Fixture-Zeilen gerendert; ` +
        `Gruppenordnung ${isoToDe(iso(15))} < ${isoToDe(iso(45))} (Asc); ` +
        `Probability der Renewals=[${renewalProbabilities.join(',')}]; ` +
        `B4: 0 User mit UserRoleId → Scope team degeneriert zur user-Sicht, ` +
        `Team-Aspekt von AC5 in der Test-Org nicht verifizierbar.`,
    });
  });

  test.afterAll(async () => {
    // Teardown-Haus: Kinder vor Eltern — Tasks, dann Renewals, dann Originale,
    // dann Accounts.
    for (const f of FIXTURES) if (f.taskId) deleteRecord('Task', f.taskId);
    for (const f of FIXTURES) if (f.renewalId) deleteRecord('Opportunity', f.renewalId);
    for (const f of FIXTURES) {
      deleteRecord('Opportunity', f.origId);
      deleteRecord('Account', f.acctId);
    }
    // Leak-Sweep: keine Fixture-Renewal darf übrig bleiben (eine Spec, die Org-
    // Records anlegt, leiert sonst einen Datensatz pro Lauf — SCRUM-497-Befund).
    const left = soqlCount(`SELECT COUNT() FROM Opportunity WHERE Name LIKE 'Renewal: ${TAG}%'`);
    expect(left, 'Fixture-Leck: Renewals nach dem Cleanup noch in der Org').toBe(0);
  });
});