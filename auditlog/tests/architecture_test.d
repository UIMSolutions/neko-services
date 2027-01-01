/// The layer rules. The compiler cannot enforce them, this test does.
module tests.architecture_test;

import std.algorithm : any, canFind, filter, map, sort, startsWith;
import std.array : array, join, replace, split;
import std.file : dirEntries, readText, SpanMode;
import std.path : pathSplitter;
import std.regex : matchAll, regex, replaceAll;
import std.string : indexOf, strip;

private enum root = "source/neko/services/auditlog";
private enum prefix = "neko.services.auditlog.";

/// Layer -> what it may import besides itself.
private immutable string[][string] allowed;

shared static this() {
  allowed = [
    "domain": [],
    "ports": ["domain", "application.dtos"],
    "application": ["domain", "ports"],
    "persistence": ["domain", "ports"],
    "infrastructure": ["domain", "ports"],
    "presentation": ["domain", "ports", "application.dtos", "infrastructure.configuration"],
    "bootstrap": ["domain", "ports", "application", "persistence", "infrastructure", "presentation"],
  ];
}

private string[] violations(string layer, string file, string source) {
  auto code = source.replaceAll(regex(`/\*[\s\S]*?\*/|//[^\n]*`), "");
  auto tests = code.indexOf("\nunittest {"); // unit tests stand at the end and may use adapters
  if (tests >= 0)
    code = code[0 .. tests];
  string[] found;
  foreach (m; code.matchAll(regex(`\bimport\s+([^;:"(]+)[;:]`)))
    foreach (part; m[1].split(",")) {
      auto name = part.split("=")[$ - 1].strip;
      bool ok;
      if (name.startsWith("neko.services.auditlog")) {
        auto inner = name.startsWith(prefix) ? name[prefix.length .. $] : "";
        ok = ([layer] ~ allowed[layer]).any!(a => inner == a || inner.startsWith(a ~ "."));
      } else
        ok = !(["domain", "ports", "application"].canFind(layer) && (name.startsWith("vibe.") || name.startsWith("d2sqlite3")));
      if (!ok)
        found ~= file ~ ": " ~ layer ~ " must not import " ~ name;
    }
  return found;
}

unittest { // the check itself works
  assert(violations("domain", "f", "import neko.services.auditlog.ports;").length == 1);
  assert(violations("domain", "f", "import neko.services.auditlog;").length == 1);
  assert(violations("application", "f", "import vibe.http.server : X;").length == 1);
  assert(violations("application", "f", "// import vibe.d;\nimport neko.services.auditlog.domain;").length == 0);
}

unittest {
  string[] all;
  size_t files;
  foreach (e; dirEntries(root, "*.d", SpanMode.depth)) {
    auto path = e.name[root.length + 1 .. $];
    auto layer = path.pathSplitter.front;
    if (layer == "package.d")
      continue;
    assert(layer in allowed, "Unknown layer: " ~ layer);
    files++;
    all ~= violations(layer, path, readText(e.name));
  }
  assert(files > 100, "The test must run in the project directory");
  assert(all.length == 0, "\n" ~ all.join("\n"));
}

unittest { // templates and navigation have all translations
  import neko.services.auditlog.presentation.i18n : catalog;
  import neko.services.auditlog.presentation.web.view : View;
  import neko.services.auditlog : allPermissions;
  import std.algorithm : count;

  auto de = catalog("de"), fr = catalog("fr"), ja = catalog("ja");
  string[] missing;
  void need(string key) {
    if (key !in de || key !in fr || key !in ja)
      missing ~= key;
  }

  foreach (e; dirEntries("views", "*.dt", SpanMode.shallow))
    foreach (m; readText(e.name).matchAll(regex(`\bt\("([^"]+)"`)))
      need(m[1]);
  foreach (m; readText(root ~ "/presentation/web/pages.d").matchAll(regex(`(?:view\.t|page)\("([^"]+)"`)))
    need(m[1]);
  View v;
  v.caller.permissions = allPermissions;
  foreach (n; v.navigation)
    need(n.label);
  foreach (key; de.byKey)
    need(key);
  foreach (key; fr.byKey)
    need(key);
  foreach (key; ja.byKey) {
    need(key);
    if (key in de && key in fr)
      assert(key.count("%s") == de[key].count("%s") && key.count("%s") == fr[key].count("%s") && key.count("%s") == ja[key].count("%s"), key);
  }
  assert(missing.length == 0, missing.join(", "));
}
