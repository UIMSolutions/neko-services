/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Languages of the console, the error messages and the command line: en, de, fr and ja.
///
/// The English text is the key (as with gettext), so a missing translation shows English and never a technical key. The
/// catalogs are resources/messages/de.json, fr.json and ja.json; `{0}`, `{1}` stand for values.
/// Messages of the core are English as well. `message` translates them at the edge: it finds the template that fits.
module neko.services.database.presentation.i18n;

import std.algorithm : all, canFind, countUntil, endsWith, map, sort, startsWith;
import std.array : appender, array, replace, split;
import std.conv : to;
import std.string : indexOf, strip, toLower;
import vibe.data.json : Json, parseJsonString;

@safe:

struct Language {
    string code, name; /// name in the language itself
}

static immutable Language[] languages = [Language("en", "English"), Language("de", "Deutsch"), Language("fr", "Français"), Language("ja", "日本語")];

bool isLanguage(string code) {
    return languages.canFind!(l => l.code == code);
}

/// The text in this language; `{0}` and so on are replaced by the values.
string translate(Args...)(string language, string text, Args values) {
    string[] parts;
    foreach (v; values)
        parts ~= v.to!string;
    return fill(lookup(language, text), parts);
}

/// A finished message of the core in this language. Values inside stay as they are.
string message(string language, string text) {
    return language == "en" ? text : translated(language, text, 0);
}

/// First choice that is known: the saved one, then the browser's (Accept-Language), then `fallback`.
string chooseLanguage(string saved, string acceptLanguage, string fallback) {
    if (isLanguage(saved))
        return saved;
    struct Wish {
        string code;
        double weight;
    }

    Wish[] wishes;
    foreach (part; acceptLanguage.split(",")) {
        auto fields = part.split(";");
        if (fields.length == 0)
            continue;
        auto code = fields[0].strip.toLower;
        auto dash = code.indexOf('-');
        double weight = 1;
        foreach (f; fields[1 .. $])
            if (f.strip.startsWith("q="))
                try
                    weight = f.strip[2 .. $].to!double;
                catch (Exception)
                    weight = 0;
        wishes ~= Wish(dash > 0 ? code[0 .. dash] : code, weight);
    }
    wishes.sort!((a, b) => a.weight > b.weight, SwapStrategy.stable);
    foreach (w; wishes)
        if (w.weight > 0 && isLanguage(w.code))
            return w.code;
    return isLanguage(fallback) ? fallback : "en";
}

/// All texts of a language with their translation; for the tests.
const(string[string]) catalog(string language) {
    return catalogOf(language).texts;
}

private:

import std.algorithm.mutation : SwapStrategy;

struct Template {
    string key;
    string[] literals; // text around the placeholders, one more than placeholders
    size_t[] order; // number of each placeholder
    size_t weight; // length of the literals
}

struct Catalog {
    string[string] texts;
    Template[] templates; // the most specific ones first
}

Catalog[string] catalogs; // of this thread

ref Catalog catalogOf(string language) @trusted {
    if (auto known = language in catalogs)
        return *known;
    Catalog c;
    if (language == "de")
        c = parse(import("messages/de.json"));
    else if (language == "fr")
        c = parse(import("messages/fr.json"));
    else if (language == "ja")
        c = parse(import("messages/ja.json"));
    catalogs[language] = c;
    return catalogs[language];
}

Catalog parse(string json) {
    Catalog c;
    foreach (key, value; parseJsonString(json).get!(Json[string])) {
        c.texts[key] = value.get!string;
        if (!key.canFind("{0}"))
            continue;
        Template t;
        t.key = key;
        auto rest = key;
        for (;;) {
            auto at = rest.indexOf('{');
            while (at >= 0 && !(at + 2 < rest.length && rest[at + 1] >= '0' && rest[at + 1] <= '9' && rest[at + 2] == '}')) {
                auto next = rest[at + 1 .. $].indexOf('{');
                at = next < 0 ? -1 : at + 1 + next;
            }
            if (at < 0)
                break;
            t.literals ~= rest[0 .. at];
            t.order ~= rest[at + 1] - '0';
            rest = rest[at + 3 .. $];
        }
        t.literals ~= rest;
        foreach (l; t.literals)
            t.weight += l.length;
        if (t.weight >= 5) // less would fit to anything
            c.templates ~= t;
    }
    c.templates.sort!((a, b) => a.weight > b.weight || a.weight == b.weight && a.key < b.key);
    return c;
}

string lookup(string language, string text) {
    if (language == "en")
        return text;
    auto found = text in catalogOf(language).texts;
    return found is null || found.length == 0 ? text : *found;
}

string fill(string text, const string[] values) {
    if (values.length == 0)
        return text;
    auto r = appender!string;
    for (size_t i; i < text.length; ++i) {
        if (text[i] == '{' && i + 2 < text.length && text[i + 2] == '}' && text[i + 1] >= '0' && text[i + 1] - '0' < values.length) {
            r ~= values[text[i + 1] - '0'];
            i += 2;
        } else
            r ~= text[i];
    }
    return r[];
}

string translated(string language, string text, int depth) {
    auto exact = lookup(language, text);
    if (exact !is text || depth > 3)
        return exact;
    foreach (ref t; catalogOf(language).templates) {
        auto values = match(t, text);
        if (values is null)
            continue;
        foreach (ref v; values) // "Row 2: Not a number: x" holds another message
            v = translated(language, v, depth + 1);
        return fill(lookup(language, t.key), values);
    }
    return text;
}

/// Values of the placeholders by number, or null.
string[] match(ref const Template t, string text) {
    if (!text.startsWith(t.literals[0]) || !text.endsWith(t.literals[$ - 1])
        || text.length < t.literals[0].length + t.literals[$ - 1].length)
        return null;
    auto rest = text[t.literals[0].length .. $ - t.literals[$ - 1].length];
    auto values = new string[10];
    foreach (i, number; t.order) {
        if (i + 1 == t.order.length) {
            values[number] = rest;
            break;
        }
        auto at = rest.indexOf(t.literals[i + 1]);
        if (at < 0)
            return null;
        values[number] = rest[0 .. at];
        rest = rest[at + t.literals[i + 1].length .. $];
    }
    return values;
}

unittest {
    assert(chooseLanguage("ja", "fr", "en") == "ja" && chooseLanguage("xx", "es, fr-CA;q=0.8, en;q=0.9", "fr") == "en");
    assert(chooseLanguage("", "es", "fr") == "fr" && chooseLanguage("", "de-AT,en;q=0.5", "en") == "de" && chooseLanguage("", "", "") == "en" && chooseLanguage("", "fr;q=0", "en") == "en");
    assert(translate("en", "{0} of {1}", 1, "{0}") == "1 of {0}");
    assert(translate("fr", "no such text {0}", 3) == "no such text 3"); // clean fallback
    auto c = parse(`{"Table not found: {0}": "Table introuvable : {0}", "Table {0}, row {1}: {2}": "Table {0}, ligne {1} : {2}", "Not a number: {0}": "Pas un nombre : {0}"}`);
    catalogs["xx"] = c;
    scope (exit)
        catalogs.remove("xx");
    assert(translated("xx", "Table not found: orders", 0) == "Table introuvable : orders");
    assert(translated("xx", "Table t, row 12: Not a number: x", 0) == "Table t, ligne 12 : Pas un nombre : x");
    assert(translated("xx", "Something else", 0) == "Something else");
}
