import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';
import path from 'node:path';

/**
 * [SCRUM-547] Sales-Regionsumplanung — E2E-Maßstabsträger.
 *
 * Auftrag aus Architect-Übergabe (Jira 24912/24914/24916):
 *  - 2000 Kunden seeden (Apex, 4×500-Slices), davon 50 mit offener Arbeit
 *    (Opp/Case/Task gemäß D-2) plus geschlossene Gegenstücke.
 *  - Plan über den echten Pfad: LWC-Quick-Action „Vorschau berechnen",
 *    Freigabe per Standard-Record (Status „Freigegeben", VR-1-Datum).
 *  - Echte 101-Job-Kette (One-Shot-Scheduler), Polling auf „Abgeschlossen".
 *  - Verifikation: alle Zeilen rechnungsfähig, Kunden auf Ziel-Owner,
 *    offene Arbeit nach D-2 mitgewandert, geschlossene geblieben,
 *    Executed_At__c gesetzt, keine Governor-Fehler in echten Transaktionen.
 *  - Löschplan danach (scr547-e2e-clean.apex).
 *
 * Negativ-CRUD/FLS (Haus-Regel): gedeckt durch SCRUM547RealignmentFlsTest
 * (runAs, echte Org-FLS) — eigenständiger Re-Run 21.12.: 25 Runs, 0 % Fail.
 *
 * Auth: Frontdoor via globalSetup/storageState (Haus-Regel).
 * Keine networkidle-Asserts auf Lightning (Haus-Regel).
 */

const ORG = 'Test-Org';
const FIXTURE_PREFIX = 'TEST-SCRUM547-K';
const POSTAL_PREFIX = '999';
const APEX_SEED = path.resolve(__dirname, 'scr547-e2e-seed.apex');
const APEX_CLEAN = path.resolve(__dirname, 'scr547-e2e-clean.apex');

function sfApex(file: string): string {
  return execSync(`sf apex run --target-org ${ORG} --file ${file} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 64 * 1024 * 1024,
  });
}

function sfQuery(soql: string): any {
  const out = execSync(
    `sf data query --target-org ${ORG} --query "${soql.replace(/"/g, '\\"')}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] },
  );
  const raw = out.slice(out.indexOf('{'));
  const d = JSON.parse(raw);
  if (d.status !== 0) throw new Error(`SOQL failed: ${JSON.stringify(d.messages ?? d)}`);
  return d.result;
}

test.describe('SCRUM-547 Regionsumplanung — E2E', () => {
  test('seed materialisiert 2000 Fixture-Kunden mit offener Arbeit', async () => {
    // Skeleton-Commit (Haus-Regel: Spec entsteht früh). Wird ausgebaut.
    sfApex(APEX_SEED);
    const r = sfQuery(`SELECT COUNT() FROM Account WHERE Name LIKE '${FIXTURE_PREFIX}%'`);
    expect(r.totalSize, '2000 Fixture-Accounts geseedet').toBe(2000);
  });
});
