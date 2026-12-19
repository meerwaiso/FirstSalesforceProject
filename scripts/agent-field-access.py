#!/usr/bin/env python3
"""agent-field-access.py — the tool users see every custom field, without anyone assigning anything per ticket.

Why: a new field is invisible until a permission set grants it AND that set is
assigned to the user who reads it. Every ticket brought its own sets, and every
ticket someone forgot the assignment for the CLI user: "No such column" on a field
that exists (SCRUM-382, 386, 388, 390, 398, 421, 537, 538). In the Prod validation
an assignment is impossible (check-only saves no records), so the drift gate had to
tolerate those failures, and in SCRUM-537 that tolerance hid 20 real ones.

The fix: ONE permission set, Agent_Field_Access, generated from this repository and
assigned ONCE per org to the tool users (devops-agent and the owner). Because the
assignment already exists, the set simply travels with every deploy and validation
and the new field is visible in the same transaction.

  scripts/agent-field-access.py              regenerate the permission set file
  scripts/agent-field-access.py --check [--base origin/master]
                                             exit 1 if the file is not what the repo says (CI);
                                             with --base also every release manifest the branch
                                             adds that ships fields must ship this set too
  scripts/agent-field-access.py --deploy Test-Org
                                             deploy it to a sandbox-like org, MERGED with what
                                             the org's copy already grants (see below)

Never edit the permission set by hand — the CI check rejects it.

Merge on --deploy, measured 18.12.2026 in Test-Org: deploying a permission set
REPLACES its field permissions (v1 with fields A+B, then v2 with A only -> B gone).
Two branches deploying their own copy would strip each other's fields. --deploy
therefore keeps every grant the org's copy already has and adds this branch's.
Prod-Org is refused: Prod gets the set from master through the normal release.

Business permission sets for real users stay per ticket and per release. This set
is for the tool users only; scripts/fls-gate.py does not count it as the grant a
new field needs (check A), only as the assignment that makes it visible (check B).
"""
import argparse, json, pathlib, re, subprocess, sys, tempfile

NAME = "Agent_Field_Access"
ROOT = pathlib.Path(__file__).resolve().parent.parent
OBJECTS = ROOT / "force-app/main/default/objects"
TARGET = ROOT / f"force-app/main/default/permissionsets/{NAME}.permissionset-meta.xml"
READ_ONLY_TYPES = {"Summary", "AutoNumber"}


def tag(xml, name):
    m = re.search(rf"<{name}>([^<]*)</{name}>", xml)
    return m.group(1).strip() if m else None


def custom_objects():
    """{object: full CRUD?} for the object permissions.

    Custom objects get full CRUD (no Custom Metadata, no custom settings). The standard
    objects in this repository get Read only: Salesforce refuses Read on a custom object
    whose master is a standard object without Read on that master ("Permission Read
    OpenOpportunityHistory__c depends on permission(s): Read Account", measured 18.12.2026).
    User takes no object permission, and neither does Activity: it only holds the Task/Event
    custom fields. An <objectPermissions> for Activity is accepted on deploy, but every second
    run then dropped the Activity field grants again (measured 19.12.2026, SCRUM-542, run by
    run: 358 grants -> 357 -> 358)."""
    out = {}
    for d in sorted(OBJECTS.iterdir()):
        if not d.is_dir() or d.name.endswith("__mdt") or d.name in ("User", "Activity"):
            continue
        if not d.name.endswith("__c"):
            out[d.name] = False
            continue
        meta = d / f"{d.name}.object-meta.xml"
        if meta.is_file() and tag(meta.read_text(encoding="utf-8"), "customSettingsType"):
            continue
        out[d.name] = True
    return out


def fields():
    """(object, field, editable) for every custom field a permission set may carry.

    Left out, each because Salesforce refuses or ignores the entry:
      __mdt objects     FLS is not enforced on Custom Metadata (fls-gate.py, measured 25.09.2026)
      required=true     "You cannot deploy to a required field" (SCRUM-451, measured)
      MasterDetail      access follows the parent record, no field permission exists
    Formula, roll-up summary and auto-number fields are read-only."""
    out = []
    for p in sorted(OBJECTS.glob("*/fields/*.field-meta.xml")):
        obj = p.parent.parent.name
        if obj.endswith("__mdt"):
            continue
        xml = p.read_text(encoding="utf-8")
        if tag(xml, "required") == "true" or tag(xml, "type") == "MasterDetail":
            continue
        fld = p.name.removesuffix(".field-meta.xml")
        editable = "<formula>" not in xml and tag(xml, "type") not in READ_ONLY_TYPES
        out.append((obj, fld, editable))
    return out


def render(field_rows, object_rows):
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        "<!-- GENERATED by scripts/agent-field-access.py - do not edit by hand, the CI check rejects it.",
        "     Tool users only (devops-agent, owner), assigned once per org. Not a business permission set. -->",
        '<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">',
        "    <description>Generated by scripts/agent-field-access.py: every custom field and object, for the "
        "tool users only (assigned once per org). Business users get the ticket permission sets.</description>",
    ]
    for obj, fld, editable in sorted(field_rows):
        lines += ["    <fieldPermissions>",
                  f"        <editable>{'true' if editable else 'false'}</editable>",
                  f"        <field>{obj}.{fld}</field>",
                  "        <readable>true</readable>",
                  "    </fieldPermissions>"]
    lines += ["    <hasActivationRequired>false</hasActivationRequired>",
              "    <label>Agent Field Access (generated, tool users only)</label>"]
    for obj, crud in sorted(object_rows.items()):
        w = "true" if crud else "false"
        lines += ["    <objectPermissions>",
                  f"        <allowCreate>{w}</allowCreate>",
                  f"        <allowDelete>{w}</allowDelete>",
                  f"        <allowEdit>{w}</allowEdit>",
                  "        <allowRead>true</allowRead>",
                  "        <modifyAllRecords>false</modifyAllRecords>",
                  f"        <object>{obj}</object>",
                  "        <viewAllRecords>false</viewAllRecords>",
                  "    </objectPermissions>"]
    lines.append("</PermissionSet>")
    return "\n".join(lines) + "\n"


def sf_query(org, soql, tooling=False):
    r = subprocess.run(["sf", "data", "query", "-o", org, "-q", soql, "--json"] + (["-t"] if tooling else []),
                       capture_output=True, text=True)
    try:
        d = json.loads(r.stdout[r.stdout.index("{"):])
    except ValueError:
        sys.exit(f"agent-field-access: no answer from {org} — not deploying blind.\n{r.stderr[-400:]}")
    if d.get("status") != 0:
        sys.exit(f"agent-field-access: query failed in {org}: {d.get('message')}")
    return d["result"]["records"]


def grant_key(field):
    """FieldPermissions.Field as the set's XML names it. A custom field on Task/Event lives on
    Activity in metadata (<field>Activity.X__c</field>), but Salesforce stores and returns
    the grant as two rows, Task.X__c and Event.X__c (measured 19.12.2026, SCRUM-542:
    Activity.Missed_Call_Counted__c -> rows Task.Missed_Call_Counted__c, Event.Missed_...).
    Read as-is, the read-back reported the field missing and the gate went red."""
    o, f = field.split(".", 1)
    return ("Activity", f) if o in ("Task", "Event") and f.endswith("__c") else (o, f)


def deploy(org):
    if "prod" in org.lower():
        sys.exit("agent-field-access: refusing Prod — Prod gets this set from master with the release.")
    want_f = {(o, f): e for o, f, e in fields()}
    want_o = custom_objects()

    # What exists in the org: a field or object not deployed yet cannot be granted.
    # Tooling API on purpose: the data API's FieldDefinition hides every field the user
    # cannot see (measured 18.12.2026: Opportunity.Loss_Reason__c exists, data API omits
    # it, Tooling API lists it) — exactly the fields this script is for.
    objs = sorted({o for o, _ in want_f} | set(want_o))
    da_o = {r["QualifiedApiName"] for r in sf_query(
        org, "SELECT QualifiedApiName FROM EntityDefinition WHERE QualifiedApiName IN ("
        + ",".join(f"'{o}'" for o in objs) + ")", tooling=True)}
    da_f = set()
    for i in range(0, len(objs), 6):
        chunk = [o for o in objs[i:i + 6] if o in da_o]
        if not chunk:
            continue
        for r in sf_query(org, "SELECT EntityDefinition.QualifiedApiName, QualifiedApiName FROM FieldDefinition "
                               "WHERE EntityDefinition.QualifiedApiName IN ("
                               + ",".join(f"'{o}'" for o in chunk) + ")", tooling=True):
            da_f.add((r["EntityDefinition"]["QualifiedApiName"], r["QualifiedApiName"]))
    missing = sorted(f"{o}.{f}" for o, f in want_f if (o, f) not in da_f)

    # Merge with the org's copy (replace semantics, see the header).
    have_f = {grant_key(r["Field"]): r["PermissionsEdit"] for r in sf_query(
        org, f"SELECT Field, PermissionsEdit FROM FieldPermissions WHERE Parent.Name = '{NAME}'")}
    have_o = {r["SobjectType"]: r["PermissionsCreate"] for r in sf_query(
        org, f"SELECT SobjectType, PermissionsCreate FROM ObjectPermissions WHERE Parent.Name = '{NAME}'")}
    merged_f = dict(have_f)
    merged_f.update({k: e for k, e in want_f.items() if k in da_f})
    merged_o = dict(have_o)
    merged_o.update({o: c for o, c in want_o.items() if o in da_o})
    neu = sorted(f"{o}.{f}" for o, f in merged_f if (o, f) not in have_f)

    def put():
        with tempfile.TemporaryDirectory() as tmp:
            t = pathlib.Path(tmp)
            (t / "sfdx-project.json").write_text(json.dumps(
                {"packageDirectories": [{"path": "force-app", "default": True}], "sourceApiVersion": "67.0"}))
            ps = t / f"force-app/main/default/permissionsets/{NAME}.permissionset-meta.xml"
            ps.parent.mkdir(parents=True)
            ps.write_text(render([(o, f, e) for (o, f), e in merged_f.items()], merged_o), encoding="utf-8")
            r = subprocess.run(["sf", "project", "deploy", "start", "-o", org, "-d", "force-app",
                                "--wait", "15", "--json"], cwd=t, capture_output=True, text=True)
        try:
            d = json.loads(r.stdout[r.stdout.index("{"):])
        except ValueError:
            sys.exit(f"agent-field-access: deploy to {org} gave no readable answer.\n{r.stderr[-400:]}")
        if d.get("status") != 0 or not (d.get("result") or {}).get("success"):
            fails = ((d.get("result") or {}).get("details") or {}).get("componentFailures") or []
            fails = fails if isinstance(fails, list) else [fails]
            for f in fails:
                print(f"  {f.get('fullName')}: {f.get('problem')}")
            sys.exit(f"agent-field-access: deploy to {org} FAILED: {d.get('message', '')[:300]}")

    def granted():
        return {grant_key(r["Field"]) for r in sf_query(
            org, f"SELECT Field FROM FieldPermissions WHERE Parent.Name = '{NAME}'")}

    # Deploy only when something changes. Salesforce stores an Activity field grant as two
    # rows (Task.X, Event.X); redeploying the same set with Activity.X DELETES those rows,
    # the next deploy creates them again (measured 19.12.2026, SCRUM-542, three runs in a
    # row: 358 -> 357 -> 358 grants, identical XML). So: no deploy when the org already
    # holds every grant, and one more deploy when only Activity grants went missing.
    edit_changed = any(have_f.get(k) is not None and have_f[k] != e for k, e in merged_f.items())
    if neu or set(merged_o) - set(have_o) or edit_changed:
        put()
        nach = granted()
        if any(k[0] == "Activity" and k in merged_f and k not in nach for k in merged_f):
            put()
    else:
        print(f"agent-field-access: {org} already holds every grant — no deploy")

    # Read back instead of trusting the deploy.
    jetzt = granted()
    fehlt = sorted(f"{o}.{f}" for o, f in want_f if (o, f) in da_f and (o, f) not in jetzt)
    print(f"agent-field-access: {org} — {len(jetzt)} field grant(s), {len(neu)} new"
          + (f": {', '.join(neu[:8])}{' …' if len(neu) > 8 else ''}" if neu else ""))
    if missing:
        print(f"  not in {org} yet, granted on the next run after their deploy: "
              f"{', '.join(missing[:8])}{' …' if len(missing) > 8 else ''}")
    if fehlt:
        sys.exit(f"agent-field-access: read-back is missing {', '.join(fehlt[:8])}")

    who = sf_query(org, f"SELECT Assignee.Name FROM PermissionSetAssignment WHERE PermissionSet.Name = '{NAME}'")
    names = sorted({r["Assignee"]["Name"] for r in who})
    print(f"  assigned to: {', '.join(names) if names else 'NOBODY'}")
    if not names:
        print(f"  ONE-TIME step for this org: sf org assign permset -n {NAME} -o {org} "
              f"(plus -b <owner's username> for the owner)")
    return 0


def manifests_without_set(base):
    """New release manifests that ship custom fields but not Agent_Field_Access.

    Releases to Prod go per ticket manifest (manifest/scrumNNN-phase1-fields.xml), not as
    the whole force-app. A manifest that ships a field without this set leaves the field
    invisible to the tool users in Prod — the same failure, one step later."""
    r = subprocess.run(["git", "diff", "--name-only", "--diff-filter=A", f"{base}...HEAD", "--", "manifest"],
                       capture_output=True, text=True, cwd=ROOT)
    if r.returncode != 0:
        sys.exit(f"agent-field-access: git diff against {base} failed — not checking blind.\n{r.stderr}")
    bad = []
    for name in r.stdout.split():
        if "destructive" in name.lower() or not name.endswith(".xml"):
            continue
        xml = (ROOT / name).read_text(encoding="utf-8")
        typen = re.findall(r"<types>(.*?)</types>", xml, re.S)
        felder = [m for t in typen if "<name>CustomField</name>" in t
                  for m in re.findall(r"<members>([^<]+)</members>", t) if "__mdt." not in m]
        sets = [m.strip() for t in typen if "<name>PermissionSet</name>" in t
                for m in re.findall(r"<members>([^<]+)</members>", t)]
        if felder and NAME not in sets and "*" not in sets:
            bad.append(name)
    return bad


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--check", action="store_true")
    g.add_argument("--deploy", metavar="ORG")
    ap.add_argument("--base", help="with --check: also check the release manifests this branch adds")
    a = ap.parse_args()

    if a.deploy:
        return deploy(a.deploy)
    text = render(fields(), custom_objects())
    if a.check:
        rc = 0
        if TARGET.is_file() and TARGET.read_text(encoding="utf-8") == text:
            print(f"agent-field-access: {TARGET.name} matches the repository ({len(fields())} fields).")
        else:
            print(f"::error title=Agent_Field_Access out of date::{TARGET.relative_to(ROOT)} does not match "
                  f"the fields in this repository. Run scripts/agent-field-access.py and commit the result "
                  f"(never edit it by hand).")
            rc = 1
        if a.base:
            for m in manifests_without_set(a.base):
                print(f"::error title=Release manifest without Agent_Field_Access::{m} ships custom fields "
                      f"but not PermissionSet {NAME}. Add <members>{NAME}</members> under PermissionSet, "
                      f"otherwise the tool users cannot see the fields in Prod after the release.")
                rc = 1
        return rc
    TARGET.write_text(text, encoding="utf-8")
    print(f"agent-field-access: wrote {TARGET.relative_to(ROOT)} ({len(fields())} fields, "
          f"{len(custom_objects())} objects).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
