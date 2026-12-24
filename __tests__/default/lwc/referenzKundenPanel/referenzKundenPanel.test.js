import { createElement } from 'lwc';
import ReferenzKundenPanel from 'c/referenzKundenPanel';

// Apex-Imports als virtual modules mocken. Factory-Form = LAZY DELEGATE
// (Haus-Praezedenz commissionFinanceOverview): Kapselt die Factory die
// Mock-Variable direkt, bekommt die Komponente einen unkonfigurierten
// Stub — jeder Call antwortet undefined (hier gemessen, 24.12.2026).
// mock*-Praefix + Timer-Flush: Skill lwc-jest-testing.
const mockGetAvailableReferences = jest.fn();
const mockRequestReference = jest.fn();
const mockGetMyRequests = jest.fn();
const mockGetContactData = jest.fn();
jest.mock(
    '@salesforce/apex/ReferenzAnfrageController.getAvailableReferences',
    () => ({ default: (...args) => mockGetAvailableReferences(...args) }),
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/ReferenzAnfrageController.requestReference',
    () => ({ default: (...args) => mockRequestReference(...args) }),
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/ReferenzAnfrageController.getMyRequests',
    () => ({ default: (...args) => mockGetMyRequests(...args) }),
    { virtual: true }
);
jest.mock(
    '@salesforce/apex/ReferenzAnfrageController.getContactData',
    () => ({ default: (...args) => mockGetContactData(...args) }),
    { virtual: true }
);

function makePanel() {
    const element = createElement('c-referenz-kunden-panel', {
        is: ReferenzKundenPanel
    });
    element.recordId = '0065500000ABCDE';
    document.body.appendChild(element);
    return element;
}

// Skill lwc-jest-testing: Microtask-Tick + Timer-Flush, sonst ist der
// State-Update nach den Apex-Antworten noch nicht im DOM.
async function flush() {
    await Promise.resolve();
    await new Promise((r) => setTimeout(r, 0));
}

describe('c-referenz-kunden-panel', () => {
    afterEach(() => {
        document.body.innerHTML = '';
        jest.clearAllMocks();
    });

    // SCRUM-558: Controller liefert ISO ("JJJJ-MM-TT" via String.valueOf —
    // in Test-Org gemessen 24.12.2026); das Panel darf daraus KEIN
    // "Invalid Date" rendern, und die Referenzart muss als Picklist-Label
    // erscheinen (Nebenbefund). Selektoren durch die shadowRoot (Skill).
    it('renders gueltigBis from ISO without Invalid Date (SCRUM-558)', async () => {
        mockGetAvailableReferences.mockResolvedValue({
            opportunityName: 'Muster Opp',
            references: [
                {
                    id: '0015500000ABCDE',
                    name: 'Kunde Alpha',
                    industry: 'Electronics',
                    sameIndustry: true,
                    referenzart: 'Nur_Nennung',
                    ownerName: 'Erika Muster',
                    gueltigBis: '2027-12-23'
                }
            ]
        });
        mockGetMyRequests.mockResolvedValue([]);

        const element = makePanel();
        await flush();

        const cells = Array.from(
            element.shadowRoot.querySelectorAll('td')
        ).map((td) => td.textContent.trim());
        expect(cells.join('|')).not.toContain('Invalid');
        expect(cells.join('|')).toContain('2027');
        expect(cells).toContain('Nur namentliche Nennung');
    });
});