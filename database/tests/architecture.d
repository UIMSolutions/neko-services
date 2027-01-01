/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The layers: which part of the program may import which. Reads the source files.
module tests.architecture;

version (unittest):

import std.algorithm : any, canFind, find, sort, startsWith;
import std.array : join, replace;
import std.conv : to;
import std.string : chomp, indexOf;

@safe:

private enum string sourceRoot = "source/neko/services/database";
private enum string prefix = "neko.services.database";

private struct Rule {
    string layer; /// directory or file; the first rule that fits counts
    string[] allowed; /// parts of the program, each with everything below
    bool pure_; /// no vibe.d except JSON as a data type
}

private immutable Rule[] rules = [
    // The admin client for remote servers is a program of its own
    Rule("presentation/gui", ["presentation.gui"]),
    Rule("presentation", ["base", "domain", "ports", "application.dtos", "infrastructure.configuration", "presentation"]),
    Rule("application", ["base", "domain", "ports", "application"], true),
    Rule("ports", ["base", "domain", "application.dtos", "ports"], true),
    Rule("domain", ["base", "domain"], true),
    Rule("base.d", [], true),
    Rule("persistence", ["base", "domain", "ports", "application.dtos", "persistence"]),
    Rule("infrastructure", ["base", "domain", "ports", "application.dtos", "infrastructure"]),
    Rule("composition", ["base", "domain", "ports", "application", "infrastructure", "persistence", "presentation", "composition"]),
    // Facades for other programs and help for tests
    Rule("package.d", ["domain", "ports", "application", "persistence", "infrastructure", "presentation"]),
    Rule("embedded.d", ["base", "domain", "ports", "application", "infrastructure", "persistence"]),
    Rule("testing.d", []),
];

/// What breaks the rules in a module; path: below the source root. Unit tests may import anything.
private string[] violations(string path, string text) {
    import std.regex : ctRegex, matchAll;

    auto rule = rules.find!(r => path == r.layer || path.startsWith(r.layer ~ "/"));
    if (rule.length == 0)
        return [path ~ " belongs to no layer"];
    string[] found;
    auto name = path == "package.d" ? prefix : prefix ~ "." ~ path.chomp("/package.d").chomp(".d").replace("/", ".");
    if (!text.canFind("module " ~ name ~ ";"))
        found ~= path ~ ": the module should be " ~ name;
    auto tests = text.indexOf("\nunittest");
    if (tests >= 0)
        text = text[0 .. tests];
    foreach (m; text.matchAll(ctRegex!(`^\s*(?:public |private |static )*import ([\w.]+)`, "m"))) {
        auto imported = m[1].to!string;
        if (rule[0].pure_ && (imported.startsWith("vibe.") || imported.startsWith("eventcore"))
            && imported != "vibe.data.json" && imported != "vibe.data.serialization")
            found ~= path ~ " imports the framework: " ~ imported;
        if (imported == prefix || imported.startsWith(prefix ~ ".")) {
            auto part = imported == prefix ? "" : imported[prefix.length + 1 .. $];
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

    assert(violations("domain/x.d", file("domain.x", "vibe.d")).length == 1);
    assert(violations("domain/x.d", file("domain.x", "vibe.data.json : Json")) == []);
    assert(violations("domain/x.d", file("domain.x", prefix ~ ".ports")).length == 1);
    assert(violations("application/x.d", file("application.x", prefix ~ ".persistence")).length == 1);
    assert(violations("presentation/http/x.d", file("presentation.http.x", prefix ~ ".application.services")).length == 1);
    assert(violations("presentation/http/x.d", file("presentation.http.x", prefix ~ ".application.dtos")) == []);
    assert(violations("infrastructure/x.d", file("infrastructure.x", prefix)).length == 1);
    assert(violations("domain/x.d", file("domain.y", "std.array")).length == 1);
    assert(violations("other/x.d", file("other.x", "std.array")).length == 1);
}

/// All modules keep to them.
unittest {
    import std.file : dirEntries, exists, readText, SpanMode;
    import std.regex : ctRegex, replaceAll;
    import std.stdio : writeln;

    (() @trusted {
        if (!exists(sourceRoot)) {
            writeln("skipped: architecture (run the tests in the project directory)");
            return;
        }
        string[] found;
        size_t files;
        foreach (f; dirEntries(sourceRoot, "*.d", SpanMode.depth)) {
            files++;
            auto text = readText(f.name).replaceAll(ctRegex!(`^version ?\(unittest\).*$`, "m"), "");
            found ~= violations(f.name[sourceRoot.length + 1 .. $], text);
        }
        assert(files > 100, "only " ~ files.to!string ~ " files");
        assert(found.length == 0, "\n" ~ found.sort.join("\n"));
    })();
}
