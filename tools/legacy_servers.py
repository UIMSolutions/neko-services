"""Offline inventory for the three pinned UIM server snapshots."""
import argparse
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "docs/legacy-servers/routes.csv"
PORTAL = ROOT / "portal/backend/source/uim/platform/portal/presentation"
FIELDS = "source line kind path handler entity review candidate".split()
OWNERS = {
    "authentication": "accounts logins passwords passwordrules sessions login login2 login_action login2_action logout register",
    "authorization": "rights roles",
    "directory": "users groups organizations",
    "portal": "system sites sites/select",
    "provisioning": "tenants",
    "management": "apps",
}
# Candidates are review hints, never redirects or automatic method conversions.
CANDIDATES = {
    "/": "GET /", "/login": "GET /login", "/sites": "GET /sites",
    "/system/sites": "GET /sites", "/system/users": "GET /users",
    "/system/roles": "GET /roles", "/system/rights": "GET /api/v1/rights",
}


def owner(path):
    if path == "/modeller" or path.startswith("/modeller/"):
        return "uim-developer"
    if path == "/":
        return "portal"
    key = path.removeprefix("/system/").lstrip("/")
    return next((area for area, names in OWNERS.items() if key in names.split()), "review")


def extract(root):
    # These two app.d snapshots use line comments on disabled registrations.
    for name, package in (("server-systems", "system"), ("server-modeller", "modeller")):
        src = root / name / "source"
        modules = src / "servers" / package
        actions = (modules / "actions/package.d").read_text()
        entities = dict(re.findall(r'ActionCalls!\("([^"]+)", "([^"]+)"', actions))
        pages = modules / ("pages/package.d" if package == "system" else "pages/entities/package.d")
        controllers = set(re.findall(r'PageControllerCalls!\("([^"]+)"', pages.read_text()))
        for number, line in enumerate((src / "app.d").read_text().splitlines(), 1):
            code = line.partition("//")[0]
            direct = re.search(r'\.(get|post)\("([^"]+)", &(\w+)\)', code)
            family = re.search(r'AddRoutes!\("router", "([^"]+)", "(\w+)"', code)
            if direct:
                method, path, handler = direct.groups()
                kind, entity = method.upper(), ""
            elif family:
                path, handler = family.groups()
                if handler not in controllers:
                    raise ValueError(f"Missing controller for {path}")
                kind, entity = "family", entities[handler]
            else:
                continue
            yield name, number, kind, path, handler, entity, owner(path), CANDIDATES.get(path, "")

    package = root / "server-portals/source/servers/portals/package.d"
    lines = re.sub(r"\/\*.*?\*\/", lambda m: "\n" * m[0].count("\n"), package.read_text(), flags=re.S).splitlines()
    number, = [i for i, line in enumerate(lines, 1) if "className.toLower" in line]
    if "HTTPMethod.GET" not in lines[number]:
        raise ValueError("Unexpected portal registry declaration")
    yield "server-portals", number, "dynamic-GET", "/{lowercase-class}*", "DataController", "", "portal", ""


def validate(rows):
    web = (PORTAL / "web/controller.d").read_text()
    rest = (PORTAL / "rest/api.d").read_text()
    seen = set()
    for row in rows:
        key = row["source"], row["kind"], row["path"]
        if key in seen:
            raise ValueError(f"Duplicate declaration {key}")
        seen.add(key)
        candidate = row["candidate"]
        if candidate != CANDIDATES.get(row["path"], ""):
            raise ValueError(f"Unexpected candidate for {key}")
        if candidate:
            method, path = candidate.split()
            if path.startswith("/api/v1/"):
                found = ('enum base = "/api/v1";' in rest and
                         f'r.get(base ~ "{path[7:]}", api(' in rest)
            else:
                found = f'r.get("{path}", ' in web
            if method != "GET" or not found:
                raise ValueError(f"Check Portal candidate {candidate}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--extract", type=Path, help="directory containing the three source snapshots")
    args = parser.parse_args()
    if args.extract:
        records = [dict(zip(FIELDS, values)) for values in extract(args.extract)]
        validate(records)
        writer = csv.DictWriter(sys.stdout, FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)
    else:
        with CATALOG.open() as stream:
            records = list(csv.DictReader(stream))
        validate(records)
        print(f"Checked {len(records)} legacy declarations")
