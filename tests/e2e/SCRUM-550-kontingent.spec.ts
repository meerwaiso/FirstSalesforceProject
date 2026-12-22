import { test, expect } from '@playwright/test';

/**
 * SCRUM-550 — Vorverkaufte Servicestunden: E2E-Abdeckung.
 *
 * Scope laut Architect-Übergabe (Jira-Kommentar 24942):
 *  - AC8: Reststunden + nächstes Ablaufdatum auf Account und Case sichtbar
 *  - Buchungs-Erfassung über UI (AC1-Weg im UI)
 *  - Überzug-Sichtbarkeit (AC5-Weg im UI)
 *  - Monatsabschluss-Close (AC7-Weg im UI)
 *  - AC10: Monatsreport-Exaktheit (Report-Totale vs Einzelbuchungen)
 *
 * Apex-seitig gedeckt (SCRUM550*Test): AC1-4, AC6, AC7-Logik, AC9, AC11, AC12.
 */

test.describe('[SCRUM-550] Kontingent', () => {
  test.skip(true, 'Skeleton — wird befüllt (Spec entsteht früh, House-Regel)');
});