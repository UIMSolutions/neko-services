#!/usr/bin/env python3
"""Lists the texts a translation needs, or checks the catalogs in resources/messages.
  tests/texts.py          texts without a translation, for each language
  tests/texts.py --list   all texts
Messages put together in the code ("Table " ~ name ~ " created") become templates ("Table {0} created")."""
import glob, json, re, sys, os
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
R = "source/neko/services/database/"
LIT = r'"((?:[^"\\]|\\.)*)"'
unescape = lambda s: s.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")

# shown by name, from enumerations and labels computed at run time
EXTRA = """compute memory highMemory running stopped creating error info low medium high index nse partition performanceClass ecn
cube dimension sum count avg min max countDistinct sql expensive violation audit application event debug warning active scheduled
expired manual safety uploaded single multi gateway desktop CPU Errors Statements Running Idle""".split() + [
    "Check passed, nothing was changed: {0} rows in {1} tables", "Import finished: {0} rows in {1} tables",
    "{0} rows inserted", "{0} rows updated", "{0} rows deleted", "1 row inserted", "1 row updated", "1 row deleted",
    "Choose a role", "Choose a role for table {0}", "Row {0}: {1}"]

def code(path):
    """The module without unit tests and comments."""
    s = re.split(r"^(?:@safe )?unittest\b", open(path).read(), flags=re.M)[0]
    s = re.sub(r"^version \(unittest\).*$", "", s, flags=re.M)
    return re.sub(r"(?:^|(?<=\s))//.*$", "", s, flags=re.M)

def literals(s):
    """Positions of the string literals."""
    i = 0
    while i < len(s):
        if s[i] == '"':
            yield i
            i = re.compile(LIT).match(s, i).end()
        elif s[i] == "`": i = s.index("`", i + 1) + 1
        elif s[i] == "'": i = re.compile(r"'(?:[^'\\]|\\.)+'").match(s, i).end()
        else: i += 1

def expression(s, i):
    """From i to the end of the argument or statement: brackets balanced, literals skipped."""
    depth, start = 0, i
    while i < len(s):
        c = s[i]
        if c == '"':
            i = re.compile(LIT).match(s, i).end(); continue
        if c == "`":
            i = s.index("`", i + 1) + 1; continue
        if c == "'":
            i = re.compile(r"'(?:[^'\\]|\\.)+'").match(s, i).end(); continue
        if c in "([{": depth += 1
        if c in ")]}":
            if depth == 0: break
            depth -= 1
        if c in ",;" and depth == 0: break
        if c in "?:" and depth == 0: break
        i += 1
    return s[start:i]

def template(e):
    parts, cur, depth, i = [], "", 0, 0
    while i < len(e):                       # split at ~ outside of brackets
        c = e[i]
        m = re.compile(LIT).match(e, i) if c == '"' else None
        if m: cur += m[0]; i = m.end(); continue
        if c in "([{": depth += 1
        if c in ")]}": depth -= 1
        if c == "~" and depth == 0: parts.append(cur); cur = ""
        else: cur += c
        i += 1
    parts.append(cur)
    out, n = "", 0
    for p in (p.strip() for p in parts):
        m = re.fullmatch(LIT, p)
        if m: out += unescape(m[1])
        elif out.endswith("}") and out[-3:-2] == "{": continue
        else: out += "{%d}" % n; n += 1
    return out

SKIP = {"Check passed, nothing was changed: ", "Import finished: ", "Choose a role{0}"}

def texts():
    r = {}
    def add(t, f):
        if t not in SKIP and re.search(r"[A-Za-z]{2}", re.sub(r"\{\d\}", "", t)): r.setdefault(t, f)
    for f in sorted(glob.glob("views/*.dt")):
        s = open(f).read()
        for m in re.finditer(r"\bt\(\s*" + LIT, s): add(unescape(m[1]), f)
        for m in re.finditer(r"\bt\([^()\"]*\?\s*" + LIT + r"\s*:\s*" + LIT, s): add(unescape(m[1]), f); add(unescape(m[2]), f)
    for f in sorted(glob.glob(R + "presentation/web/*.d") + glob.glob(R + "presentation/http/*.d")):
        s = code(f)
        for i in literals(s):
            if re.search(r"(~|==|!=|import\(|case|\[)\s*$", s[max(0, i - 12):i]): continue
            t = template(expression(s, i))
            if re.match(r"[A-Z]", t) and not re.match(r"(SELECT|INSERT|UPDATE|DELETE|CREATE|DROP|BEGIN|ROLLBACK|COMMIT|X-|[A-Z][\w]*-[A-Z]|Basic|Bearer|GET|POST)", t) \
               and (" " in t or re.search(r"NavItem|page\(|Group", s[max(0, i - 90):i])): add(t, f)
    for f in sorted(glob.glob(R + "domain/**/*.d", recursive=True) + glob.glob(R + "application/**/*.d", recursive=True)
                    + glob.glob(R + "persistence/mappers/*.d")):
        s = code(f)
        for m in re.finditer(r"throw new \w+\(|enforce(?:!\w+)?\(|(?:check|fail|reject|refuse|require)\w*\(", s):
            i = m.end()
            while True:
                e = expression(s, i)
                if '"' in e and not re.search(r"[=!]=|&&|\|\|", re.sub(LIT, "", e)):
                    add(template(e), f)
                i += len(e)
                if i >= len(s) or s[i] not in ",?:": break
                i += 1
    s = code(R + "domain/services/diagnosis.d")
    for m in re.finditer(r'\],\s*' + LIT + r',\s*' + LIT + r'\)|Rule\(null, ' + LIT + r',\s*' + LIT, s):
        for t in m.groups():
            if t: add(unescape(t), "diagnosis.d")
    for m in re.finditer(r'RoleDef\(tenant, "\w+", ' + LIT, code(R + "domain/entities/permission.d")): add(m[1], "permission.d")
    for t in EXTRA: add(t, "values of enumerations")
    return r

if __name__ == "__main__":
    all_ = texts()
    if "--list" in sys.argv:
        print("\n".join(f"{f.split('/')[-1]}\t{t!r}" for t, f in all_.items())); sys.exit()
    status = 0
    for lang in ("de", "fr", "ja"):
        cat = json.load(open(f"resources/messages/{lang}.json"))
        missing = [t for t in all_ if not cat.get(t)]
        broken = [k for k, v in cat.items() if sorted(set(re.findall(r"\{\d\}", k))) != sorted(set(re.findall(r"\{\d\}", v)))]
        print(f"{lang}: {len(all_) - len(missing)} of {len(all_)} texts, {len(broken)} with other placeholders")
        for t in missing + broken: print("  ", repr(t)); status = 1
    sys.exit(status)
