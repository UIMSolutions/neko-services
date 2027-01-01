/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The layers: which part of the program may import which. Reads the source files.
module tests.architecture;

import uim.platform.translation;

version (unittest):
@safe:

private enum string sourceRoot = "source/uim/platform/translation";
private enum string prefix = "uim.platform.translation";

private struct Rule {
  string layer; /// directory; the most specific rule counts
  string[] allowed; /// parts of the program, each with everything below
  bool pure_; /// no vibe.d, no framework
}

private immutable Rule[] rules = [
  Rule("presentation/cli/remote", ["base", "support.files", "support.framework", "domain.enumerations", "application.dtos",
      "presentation.rest", "presentation.cli.remote"]),
  Rule("presentation/rest", ["base", "support.framework", "domain.enumerations", "application.dtos", "presentation.rest"]),
  Rule("presentation", ["support", "domain", "ports", "application.dtos", "infrastructure.configuration", "presentation"]),
  Rule("application/dtos", ["base", "domain", "application.dtos"], true), // also part of the client program
  Rule("application", ["base", "domain", "ports", "application"], true),
  Rule("ports", ["base", "domain", "application.dtos", "ports"], true),
  Rule("domain", ["base", "domain"], true),
  Rule("base.d", [], true),
  Rule("persistence", ["support", "domain", "ports", "application.dtos", "persistence"]),
  Rule("infrastructure", ["support", "domain", "ports", "application.dtos", "infrastructure"]),
  Rule("support", ["base", "support"]),
  Rule("composition", ["support", "domain", "ports", "application", "infrastructure", "persistence", "presentation", "composition"]),
];

/// What breaks the rules in a module; path: below the source root.
private string[] violations(string path, string text) {
  import std.regex : ctRegex, matchAll;

  auto rule = rules.find!(r => path == r.layer || path.startsWith(r.layer ~ "/"));
  if (path == "package.d")
    return null; // the whole library
  if (rule.length == 0)
    return [path ~ " belongs to no layer"];
  string[] found;
  auto name = prefix ~ "." ~ path.chomp("/package.d").chomp(".d").replace("/", ".");
  if (!text.canFind("module " ~ name ~ ";"))
    found ~= path ~ ": the module should be " ~ name;
  foreach (m; text.matchAll(ctRegex!(`^\s*(?:public |private )?import ([\w.]+)`, "m"))) {
    auto imported = m[1].to!string;
    if (rule[0].pure_ && (imported.startsWith("vibe.") || imported.startsWith("uim.service") || imported.startsWith("eventcore")))
      found ~= path ~ " imports the framework: " ~ imported;
    if (imported == prefix || imported.startsWith(prefix ~ ".")) {
      auto part = imported[min($, prefix.length + 1) .. $];
      if (!rule[0].allowed.any!(a => part == a || part.startsWith(a ~ ".")))
        found ~= path ~ " imports " ~ (part.length ? part : "the whole program");
    }
  }
  return found;
}

/// The rules find what they should.
unittest {
  string file(string name, string body) {
    return "module " ~ prefix ~ "." ~ name ~ ";\nimport " ~ body ~ ";\n";
  }

  assert(violations("domain/x.d", file("domain.x", "vibe.data.json : Json")).length == 1);
  assert(violations("domain/x.d", file("domain.x", prefix ~ ".ports")).length == 1);
  assert(violations("domain/x.d", file("domain.x", prefix ~ ".domain.types")) == []);
  assert(violations("application/x.d", file("application.x", prefix ~ ".persistence")).length == 1);
  assert(violations("application/dtos/x.d", file("application.dtos.x", prefix ~ ".ports")).length == 1);
  assert(violations("presentation/http/x.d", file("presentation.http.x", prefix ~ ".application.usecases")).length == 1);
  assert(violations("presentation/http/x.d", file("presentation.http.x", prefix ~ ".application.dtos")) == []);
  assert(violations("presentation/cli/remote/x.d", file("presentation.cli.remote.x", prefix ~ ".ports")).length == 1);
  assert(violations("support/x.d", file("support.x", prefix)).length == 1);
  assert(violations("domain/x.d", file("domain.y", "std.array")).length == 1);
  assert(violations("other/x.d", file("other.x", "std.array")).length == 1);
}

/// All modules keep to them.
unittest {
  import std.file : dirEntries, exists, readText, SpanMode;
  import std.stdio : writeln;

  (() @trusted {
    if (!exists(sourceRoot)) {
      writeln("SKIPPED: architecture (run the tests in the project directory)");
      return;
    }
    string[] found;
    size_t files;
    foreach (f; dirEntries(sourceRoot, "*.d", SpanMode.depth)) {
      files++;
      found ~= violations(f.name[sourceRoot.length + 1 .. $], readText(f.name));
    }
    assert(files > 100, "only " ~ files.to!string ~ " files");
    assert(found.length == 0, "\n" ~ found.sort.join("\n"));
  })();
}
