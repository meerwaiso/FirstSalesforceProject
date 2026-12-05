import { createElement } from 'lwc';
import CommissionFinanceOverview from 'c/commissionFinanceOverview';

const mockGetOverview = jest.fn();
jest.mock(
    '@salesforce/apex/CommissionFinanceOverviewController.getOverview',
    // lazy delegate: the factory must not capture the mock variable
    // at module-evaluation time, otherwise the component gets an
    // unconfigured stub and every call answers undefined.
    () => ({ default: (...args) => mockGetOverview(...args) }),
    { virtual: true }
);

const ROWS = [
    { team: 'Nord', month: '2026-01-01', total: 1000, delta: null },
    { team: 'Nord', month: '2026-02-01', total: 1500, delta: 500 },
    { team: 'Nord', month: '2026-03-01', total: 900, delta: -600 },
    { team: 'Sued', month: '2026-02-01', total: 200, delta: null }
];

function makeComponent() {
    const element = createElement('c-commission-finance-overview', {
        is: CommissionFinanceOverview
    });
    document.body.appendChild(element);
    return element;
}

// Ein Promise-Resolve genuegt in sfdx-lwc-jest nicht fuer ein Re-Render:
// die Reaktivitaet braucht mehrere Microtasks plus einen Macrotask.
async function flush(times) {
    for (let i = 0; i < (times || 1); i += 1) {
        await Promise.resolve();
        await Promise.resolve();
        await new Promise((resolve) => {
            setTimeout(resolve, 0);
        });
    }
}

function textOf(element) {
    return element.shadowRoot.textContent;
}

describe('c-commission-finance-overview', () => {
    afterEach(() => {
        document.body.innerHTML = '';
        mockGetOverview.mockReset();
    });

    it('baut eine Spalte pro Monat, aeltester zuerst', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: ROWS });
        const element = makeComponent();
        await flush(3);

        const headers = Array.from(element.shadowRoot.querySelectorAll('thead th')).map(
            (th) => th.textContent.trim()
        );
        // die erste Spalte ist die Team-Spalte
        expect(headers[0]).toBe('Team');
        expect(headers.slice(1)).toEqual(['Jan 26', 'Feb 26', 'Mär 26']);
    });

    it('zeigt eine Zeile pro Team, alphabetisch geordnet', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: ROWS });
        const element = makeComponent();
        await flush(3);

        const teamCells = Array.from(
            element.shadowRoot.querySelectorAll('tbody th')
        ).map((th) => th.textContent.trim());
        expect(teamCells).toEqual(['Nord', 'Sued']);
    });

    it('betraegt das Delta des ersten Monats keinen Wert — nicht 0', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: ROWS });
        const element = makeComponent();
        await flush(3);

        const nordCells = Array.from(element.shadowRoot.querySelectorAll('tbody tr'))[0].querySelectorAll('td');
        // Jan hat keinen Vormonat innerhalb des Fensters
        expect(nordCells[0].textContent).toContain('—');
        expect(nordCells[0].textContent).not.toContain('(0,00)');
    });

    it('farbt ein negatives Delta rot und ein positives gruenn', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: ROWS });
        const element = makeComponent();
        await flush(3);

        const nordCells = Array.from(element.shadowRoot.querySelectorAll('tbody tr'))[0].querySelectorAll('td');
        expect(nordCells[1].querySelector('.s-delta-up')).not.toBeNull();
        expect(nordCells[2].querySelector('.s-delta-down')).not.toBeNull();
        expect(nordCells[1].textContent).toContain('+500,00');
        expect(nordCells[2].textContent).toContain('-600,00');
    });

    it('laesst Luecken in der Monatsreihe leer, statt sie zu erfinden', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: ROWS });
        const element = makeComponent();
        await flush(3);

        // Sued hat nur Februar — Jan und Mraz bleiben leer
        const suedCells = Array.from(element.shadowRoot.querySelectorAll('tbody tr'))[1].querySelectorAll('td');
        expect(suedCells[0].textContent).toBe('—');
        expect(suedCells[2].textContent).toBe('—');
        expect(suedCells[1].textContent).toContain('200,00');
    });

    it('zeigt den NO_ACCESS-Zustand, wenn die Sicht auf die Abrechnung fehlt', async () => {
        mockGetOverview.mockResolvedValue({ status: 'NO_ACCESS', rows: [] });
        const element = makeComponent();
        await flush(3);

        expect(textOf(element)).toContain('Keine Berechtigung');
        expect(element.shadowRoot.querySelector('table')).toBeNull();
    });

    it('zeigt die Leer-Ansicht, wenn es keine Abrechnung gibt', async () => {
        mockGetOverview.mockResolvedValue({ status: 'OK', rows: [] });
        const element = makeComponent();
        await flush(3);

        expect(textOf(element)).toContain('Keine Abrechnungen');
        expect(element.shadowRoot.querySelector('table')).toBeNull();
    });

    it('meldiert einen Apex-Fehler mit Wiederholung', async () => {
        mockGetOverview.mockRejectedValue({ body: { message: 'Kein Zugriff' } });
        const element = makeComponent();
        await flush(3);

        expect(textOf(element)).toContain('Kein Zugriff');
        const retry = Array.from(element.shadowRoot.querySelectorAll('lightning-button')).find(
            (b) => b.label === 'Erneut versuchen'
        );
        expect(retry).toBeDefined();
    });
});
