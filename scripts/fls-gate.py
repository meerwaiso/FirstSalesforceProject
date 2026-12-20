#!/usr/bin/env python3
"""fls-gate.py — verhindert, dass ein Feld ohne wirksame FLS ausgeliefert wird.

Zwei Prüfungen, die zwei verschiedene Lücken schliessen:

  A  Entwurfslücke   neues/geändertes Feld, das kein Permission Set erwähnt
  B  Zuweisungslücke Permission Set, das das Feld gewährt, aber niemandem
                     zugewiesen ist (braucht Org-Zugang)

Lücke B hat SCRUM-382, 386, 388, 390, 398 und 421 erwischt — jedes Mal mit der
Regel bereits in AGENTS.md. Deshalb ein Gate und kein Satz.

Seit 18.12.2026 schliesst Agent_Field_Access (scripts/agent-field-access.py) Lücke
B für die Werkzeug-Benutzer dauerhaft: ein generiertes Set mit jedem Feld des Repos,
einmal je Org zugewiesen. Daraus folgen zwei Regeln hier:

  A  zählt Agent_Field_Access NICHT — ein neues Feld braucht weiterhin ein
     fachliches Permission Set für echte Anwender.
  B  zählt es mit — es ist genau die Zuweisung, die vorher pro Ticket fehlte.
  D  neu: das Feld muss in Agent_Field_Access stehen (Generator gelaufen?).

  scripts/fls-gate.py --base origin/master [--org Test-Org]
  scripts/fls-gate.py --files a.field-meta.xml ... [--org Test-Org]
"""
import argparse, csv, io, json, pathlib, re, subprocess, sys

FIELD_RE = re.compile(r"force-app/.*/objects/([^/]+)/fields/([^/]+)\.field-meta\.xml$")

# Beide Benutzer müssen ein Feld sehen können: der CLI-Benutzer, mit dem die
# Agenten und die CI arbeiten, UND der menschliche Account, der das Ergebnis
# abnimmt. Geprüft wird der Name, nicht der Benutzername — die Adressen
# unterscheiden sich je Org (Test-Org devops-agent@cline.test /
# meerwais.osmani@resourceful-bear-6f1u4j.com, Prod-Org devops-agent@cline.de /
# meerwais.osmani.3ecaf61ebe28@agentforce.com). Ein Benutzername im Skript wäre
# in der anderen Org still falsch.
REQUIRED_ASSIGNEES = ("Meerwais Osmani", "devops-agent")
AGENT_PS = "Agent_Field_Access"

_assignee_cache: dict = {}

TEST_CLASS_RE = re.compile(r"force-app/.*/classes/([^/]+)\.cls$")
COMMENT_RE = re.compile(r"/\*.*?\*/|//[^\n]*", re.S)


def ohne_kommentare(src):
    """Kommentare raus, bevor irgendetwas im Quelltext gesucht wird.

    Erster Entwurf dieser Prüfung schlug an SCRUM430RueckrufZeitfensterTest
    vorbei: im Kopfkommentar steht "No System.runAs — pure DML+SELECT", und die
    Suche fand genau diese Zeichenkette und hielt die Klasse für abgesichert.
    Ein Kommentar, der die Abwesenheit einer Sache beschreibt, darf nicht als
    ihre Anwesenheit zählen.
    """
    return COMMENT_RE.sub(" ", src)


class GateBroken(Exception):
    """Das Gate konnte seine Frage nicht stellen — nicht dasselbe wie eine Antwort."""


def sh(*cmd):
    """Gibt stdout zurück und wirft, wenn der Befehl scheitert.

    Wichtig: ein fehlgeschlagener Befehl liefert leeres stdout, und eine leere
    Antwort ist hier nie harmlos. Bei `git diff` würde sie "keine Felder
    geändert" bedeuten und das Gate still abschalten (falsch-grün); bei der
    PermissionSetAssignment-Abfrage "niemandem zugewiesen" und einen korrekten
    PR blockieren (falsch-rot). Beides muss laut scheitern.
    """
    p = subprocess.run(cmd, capture_output=True, text=True)
    if p.returncode != 0:
        raise GateBroken(f"{' '.join(cmd[:3])}… endete mit {p.returncode}: "
                         f"{(p.stderr or p.stdout).strip()[:300]}")
    return p.stdout


def changed_field_files(base):
    # Existenz der Basis zuerst prüfen: ein unbekannter Ref ist der Weg, auf dem
    # ein Gate unbemerkt aufhört zu prüfen.
    sh("git", "rev-parse", "--verify", "--quiet", f"{base}^{{commit}}")
    out = sh("git", "diff", "--name-only", "--diff-filter=AM", f"{base}...HEAD")
    return [l for l in out.splitlines() if FIELD_RE.search(l)]


def neue_felder(base):
    """Nur NEU angelegte Felder (--diff-filter=A), nicht geänderte.

    Der Unterschied trägt die ganze Prüfung unten: ein bestehendes Feld liegt in
    Prod und der CI-Benutzer ist darauf berechtigt. Ein neues Feld entsteht erst
    in der checkOnly-Validierung, und dort kann ihm niemand ein Permission Set
    zuweisen — eine Zuweisung ist ein Datensatz, kein Metadatum.
    """
    out = sh("git", "diff", "--name-only", "--diff-filter=A", f"{base}...HEAD")
    treffer = {}
    for l in out.splitlines():
        m = FIELD_RE.search(l)
        if m and not m.group(1).endswith("__mdt"):
            treffer[m.group(2)] = f"{m.group(1)}.{m.group(2)}"
    return treffer


def runas_luecke(base):
    """Neues Feld, das eine Testklasse ohne System.runAs liest oder schreibt.

    Gemessen an CI #367 (Lauf 36144475357, SCRUM-430): 274/274 Komponenten
    validiert, null Komponentenfehler, und trotzdem rot — fünf Tests scheiterten
    in Prod mit "No such column" und "fields being inaccessible", weil die
    Klasse das frische Feld als ausführender Benutzer anfasste. Die
    Schwesterklasse im selben Branch wies das Permission Set im Test zu und lief
    unter System.runAs; sie war grün.

    Die Prüfung greift bewusst nur bei NEUEN Feldern. Von den 51 Testklassen im
    Repo haben 20 kein System.runAs — keine davon schlägt an, weil ihre Felder
    längst in Prod liegen.
    """
    felder = neue_felder(base)
    if not felder:
        return []
    out = sh("git", "diff", "--name-only", "--diff-filter=AM", f"{base}...HEAD")
    befunde = []
    for l in out.splitlines():
        if not TEST_CLASS_RE.search(l):
            continue
        try:
            src = pathlib.Path(l).read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        code = ohne_kommentare(src)
        if "@isTest" not in code or "System.runAs(" in code:
            continue
        beruehrt = sorted({label for fld, label in felder.items() if fld in code})
        if beruehrt:
            befunde.append((pathlib.Path(l).name, beruehrt))
    return befunde


def is_fls_relevant(obj):
    """Custom-Metadata-Felder kennen keine FLS — die Prüfung schützt dort nichts.

    Gemessen am 25.09.2026 in Test-Org: `SELECT Bereich__c, Keyword__c FROM
    SCRUM428_KategorierRegel__mdt` liefert Zeilen, obwohl kein einziges
    fieldPermissions in force-app diese Felder gewährt. Die Falle, gegen die
    dieses Gate existiert — Feld unsichtbar, SOQL meldet 'No such column' —
    kann es bei __mdt also nicht geben.

    Die Metadata API nimmt einen fieldPermissions-Eintrag für ein __mdt-Feld
    durchaus an (Prüf-Deployment erfolgreich; ein erfundener Feldname wird mit
    "no CustomField named ..." abgelehnt, die Referenz wird also wirklich
    aufgelöst). Der Eintrag wäre demnach möglich, aber reine Form: er gewährt
    Zugriff, der ohnehin besteht. Ein Gate, das Form verlangt, bringt den
    Agenten bei, Gates mit Form zu bedienen.
    """
    return not obj.endswith("__mdt")


def is_fls_settable(path):
    """Pflichtfelder sind nicht FLS-steuerbar — Salesforce erzwingt Lesezugriff.
    Master-Detail-Felder ebenso: sie sind immer Pflicht, tragen aber kein
    <required>-Tag, und ein fieldPermissions-Eintrag fuer sie wird beim Deploy
    abgelehnt; der Zugriff folgt dem Master-Datensatz. Gemessen am 20.12.2026
    (SCRUM-547, PR #297, Lauf 50674157814): zwei MD-Felder als Befund A gemeldet."""
    try:
        xml = pathlib.Path(path).read_text(encoding="utf-8")
    except OSError:
        return True
    return "<required>true</required>" not in xml and "<type>MasterDetail</type>" not in xml


def granting_permsets(obj, fld, include_agent=False):
    hits = []
    for ps in pathlib.Path("force-app").rglob("*.permissionset-meta.xml"):
        if ps.name.startswith(AGENT_PS + ".") and not include_agent:
            continue
        xml = ps.read_text(encoding="utf-8", errors="replace")
        if f"<field>{obj}.{fld}</field>" in xml:
            hits.append(ps.name.removesuffix(".permissionset-meta.xml"))
    return hits


def assignee_names(ps, org):
    """Namen der Benutzer, die dieses Permission Set zugewiesen haben.

    Vorher zählte diese Funktion nur Zeilen, und main() schlug erst an, wenn
    KEIN gewährendes Permission Set irgendeine Zuweisung hatte. Damit genügte
    eine Zuweisung an den CLI-Benutzer: das Gate wurde grün, im Setup sah der
    Mensch das Feld nicht, und der PO lehnte das Ticket ab. Bei zwei
    gewährenden Sets reichte sogar eines von beiden.
    """
    key = (ps, org)
    if key in _assignee_cache:
        return _assignee_cache[key]
    q = ("SELECT Assignee.Name FROM PermissionSetAssignment "
         f"WHERE PermissionSet.Name='{ps}'")
    # JSON statt CSV: bei null Treffern schreibt die CLI im CSV-Format KEINE
    # Kopfzeile. Das Gate hielt "niemandem zugewiesen" deshalb für "Org nicht
    # erreichbar" und brach mit Exit 2 ab (SCRUM-538, Lauf 50287624661, 18.12.2026)
    # — genau bei dem Befund, für den es existiert. JSON unterscheidet beides:
    # status 0 mit totalSize 0 ist eine Antwort, alles andere nicht.
    out = sh("sf", "data", "query", "-o", org, "-q", q, "--json")
    try:
        d = json.loads(out[out.index("{"):])
    except ValueError:
        raise GateBroken(f"PermissionSetAssignment-Abfrage für '{ps}' lieferte "
                         f"kein JSON — Org '{org}' nicht erreichbar?")
    if d.get("status") != 0 or "result" not in d:
        raise GateBroken(f"PermissionSetAssignment-Abfrage für '{ps}' scheiterte: "
                         f"{d.get('message')}")
    names = {((r.get("Assignee") or {}).get("Name") or "").strip()
             for r in d["result"].get("records", [])} - {""}
    _assignee_cache[key] = names
    return names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base")
    ap.add_argument("--files", nargs="*")
    ap.add_argument("--org")
    a = ap.parse_args()

    files = a.files if a.files else changed_field_files(a.base or "origin/master")
    if not files:
        print("FLS-Gate: keine geänderten Felder in diesem Diff — nichts zu prüfen.")
        return 0

    failures = []
    print(f"FLS-Gate: {len(files)} geändertes/neue Feld(er)\n")
    for path in files:
        m = FIELD_RE.search(path)
        if not m:
            continue
        obj, fld = m.group(1), m.group(2)
        label = f"{obj}.{fld}"

        if not is_fls_relevant(obj):
            print(f"  {label:<44} übersprungen (Custom Metadata, FLS wird nicht erzwungen)")
            continue

        if not is_fls_settable(path):
            print(f"  {label:<44} übersprungen (Pflicht- oder Master-Detail-Feld, FLS nicht steuerbar)")
            continue

        if "<type>MasterDetail</type>" not in pathlib.Path(path).read_text(encoding="utf-8") \
                and AGENT_PS not in granting_permsets(obj, fld, include_agent=True):
            print(f"  {label:<44} D: fehlt in {AGENT_PS}")
            failures.append((label, "D", f"fehlt in {AGENT_PS} — scripts/agent-field-access.py "
                                        f"ausführen und das Ergebnis committen"))

        ps_list = granting_permsets(obj, fld)
        if not ps_list:
            print(f"  {label:<44} A: KEIN fachliches Permission Set gewährt Zugriff")
            failures.append((label, "A", "kein fieldPermissions-Eintrag in einem fachlichen "
                                        "Permission Set (Agent_Field_Access zählt hier nicht)"))
            continue

        if not a.org:
            print(f"  {label:<44} A: ok ({', '.join(ps_list)}) — B ungeprüft, keine Org")
            continue

        # Vereinigung über alle gewährenden Sets: gefragt ist, ob das FELD für
        # beide sichtbar ist, nicht ob jedes einzelne Set beide trägt. Ein
        # Leitungs-Set darf weiterhin nur an die Leitung gehen.
        erreicht = set()
        for ps in granting_permsets(obj, fld, include_agent=True):
            erreicht |= assignee_names(ps, a.org)
        fehlt = [n for n in REQUIRED_ASSIGNEES if n not in erreicht]
        if fehlt:
            print(f"  {label:<44} B: erreicht {', '.join(fehlt)} nicht")
            failures.append((label, "B", f"{', '.join(ps_list)} erreicht "
                                         f"{', '.join(fehlt)} nicht"))
        else:
            print(f"  {label:<44} ok ({', '.join(ps_list)})")

    if not a.files:
        for cls, felder in runas_luecke(a.base or "origin/master"):
            print(f"  {cls:<44} C: fasst {', '.join(felder)} ohne System.runAs an")
            failures.append((cls, "C",
                             f"neues Feld {', '.join(felder)} ohne System.runAs"))

    if not failures:
        print("\nFLS-Gate grün.")
        return 0

    print(f"\nFLS-Gate ROT — {len(failures)} Befund(e):\n")
    for label, kind, why in failures:
        print(f"  {label}: {why}")
    print("""
Warum das blockiert: ein Feld ohne wirksame FLS ist für alle unsichtbar, und
SOQL sowie Apex melden darauf 'No such column' — nicht unterscheidbar von einem
fehlenden Feld. Das hat in diesem Projekt sechs Tickets Zeit gekostet.

  Lücke A  fieldPermissions-Eintrag in ein Permission Set aufnehmen
  Lücke C  Ein NEUES Feld existiert in Prod noch nicht. Die checkOnly-
           Validierung legt Feld und Permission Set an, aber nicht die
           Zuweisung — die ist ein Datensatz, kein Metadatum. Ein Test, der
           das Feld als ausführender Benutzer liest oder schreibt, scheitert
           dort mit 'No such column' oder 'fields being inaccessible', und
           der Prod-Org Drift Gate wird rot. Hausmuster: Benutzer anlegen,
           PermissionSetAssignment im Test einfügen, DML und SOQL in
           System.runAs(u). 31 der 51 Testklassen machen es so; ein Vorbild
           ist SCRUM424FirstResponseFlsTest. Reihenfolge beachten: erst die
           Setup-Inserts, dann das fachliche DML INNERHALB von runAs, sonst
           MIXED_DML_OPERATION.

  Lücke B  sf org assign permset -n <PS> -b <Benutzer> -o <org>
           An BEIDE: den CLI-Benutzer devops-agent und den menschlichen
           Account Meerwais Osmani. Eine Zuweisung allein genügt nicht —
           genau daran sind die Abnahmen gescheitert.

Diagnose eines einzelnen Feldes: scripts/fls-check.sh <Objekt> <Feld>
Hintergrund: Skill 'salesforce-describe-first' §4""")
    return 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except GateBroken as e:
        print(f"\nFLS-Gate KONNTE NICHT PRUEFEN: {e}", file=sys.stderr)
        print("Das ist kein Befund, sondern ein kaputtes Gate. Exit 2 — weder "
              "grün noch rot.", file=sys.stderr)
        sys.exit(2)
