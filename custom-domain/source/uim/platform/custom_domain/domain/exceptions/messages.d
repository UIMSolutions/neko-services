/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The message catalog in English and German (resources/messages/
/// <language>.properties, compiled into the executable).
///
/// A message is a key plus arguments; "{0}", "{1}", … in the template are
/// replaced by the arguments. Arguments starting with "@" are catalog keys
/// themselves (terms such as "@term.role" or "@field.name") and are
/// translated too. Unknown languages fall back to English, unknown keys to
/// the key itself.
///
/// The keys text.NN hold plain English texts of the domain rules and of the
/// generic OData engine: a text matching the English pattern is translated.
/// The first match wins, so specific patterns come first.
module uim.platform.custom_domain.domain.exceptions.messages;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

private immutable string[string][string] catalogs; // language → key → text
private immutable string[2][] textPatterns; // [key, English pattern]
private immutable string[string] termKeys; // English term → key

shared static this() {
  import std.exception : assumeUnique;

  string[string][string] all;
  static foreach (language; supportedLanguages)
    all[language] = parseProperties(import("messages/" ~ language ~ ".properties"));
  auto english = all[fallbackLanguage];
  string[2][] patterns;
  string[string] terms;
  foreach (key; english.keys.sort) {
    if (key.startsWith("text."))
      patterns ~= [key, english[key]];
    else if (key.startsWith("term."))
      terms[english[key]] = key;
  }
  textPatterns = patterns.idup;
  termKeys = (() @trusted => assumeUnique(terms))();
  catalogs = (() @trusted => cast(immutable) all)();
}

/// The text of a catalog key in a language (English, then the key as fallback).
string catalogText(string language, string key) {
  if (auto texts = language in catalogs)
    if (auto t = key in *texts)
      return *t;
  if (auto t = key in catalogs[fallbackLanguage])
    return *t;
  return key;
}

/// Render a message: the template of the key with the (translated) arguments.
string renderMessage(string language, string key, const string[] args) {
  string[] values;
  foreach (a; args)
    values ~= a.length > 1 && a[0] == '@' && hasMessage(a[1 .. $]) ? catalogText(language, a[1 .. $]) : a;
  return fillPlaceholders(catalogText(language, key), values);
}

/// Is the text a key of the catalog?
bool hasMessage(string key) {
  return (key in catalogs[fallbackLanguage]) !is null;
}

/// The parts of text matching a pattern, or null.
private string[] matchPattern(string text, string pattern) pure {
  string[] parts;
  while (true) {
    auto open = pattern.indexOf('{');
    if (open < 0)
      return text == pattern ? parts ~ "" : null; // never null on success
    if (!text.startsWith(pattern[0 .. open]))
      return null;
    text = text[open .. $];
    pattern = pattern[open + 3 .. $];
    auto next = pattern.indexOf('{');
    auto literal = next < 0 ? pattern : pattern[0 .. next];
    // the last literal must close the text, the others match at their first occurrence
    auto at = literal.length == 0 ? cast(ptrdiff_t) text.length : next < 0 ? (text.endsWith(literal)
        ? cast(ptrdiff_t)(text.length - literal.length) : -1) : text.indexOf(literal);
    if (at < 0)
      return null;
    parts ~= text[0 .. at];
    text = text[at .. $];
  }
}

/// A plain English text of the domain or of the OData engine in a language
/// (unknown texts stay as they are).
string translateText(string text, string language) {
  if (language == fallbackLanguage || language !in catalogs)
    return text;
  foreach (p; textPatterns) {
    auto parts = matchPattern(text, p[1]);
    if (parts is null)
      continue;
    foreach (ref part; parts) // "Service instance" → "Service-Instanz"
      if (auto key = part in termKeys)
        part = catalogText(language, *key);
    return fillPlaceholders(catalogText(language, p[0]), parts[0 .. $ - 1]);
  }
  return text;
}

/// All message keys of a language (tests: every language is complete).
string[] catalogKeys(string language) {
  return catalogs[language].keys.sort.array;
}

///
unittest {
  assert(renderMessage("en", "error.required", ["@field.name"]) == "Name is required");
  assert(renderMessage("de", "error.required", ["@field.name"]) == "Name ist erforderlich");
  assert(renderMessage("xx", "error.notFound", ["@term.role", "ZX"]) == "Role 'ZX' not found");
  assert(renderMessage("de", "error.notFound", ["@term.certificate", "c1"]) == "Zertifikat 'c1' wurde nicht gefunden");
  assert(renderMessage("de", "no.such.key", []) == "no.such.key");
  assert(renderMessage("en", "error.required", ["@home"]) == "@home is required", "only catalog keys are translated");
  assert(translateText("Invalid status 'x' (allowed: a, b)", "de") == "Ungültiger Wert für status: 'x' (erlaubt: a, b)");
  assert(translateText("something else", "de") == "something else" && translateText("Tenant is required", "en") == "Tenant is required");
}

/// Every language has every key with the same placeholders.
unittest {
  static string placeholders(string s) {
    string[] found;
    foreach (i; 0 .. 10)
      if (s.canFind("{" ~ i.to!string ~ "}"))
        found ~= i.to!string;
    return found.join;
  }

  foreach (language; supportedLanguages) {
    assert(catalogKeys(language) == catalogKeys("en"), language);
    foreach (key, text; catalogs["en"]) {
      assert(catalogs[language][key].length, language ~ ": " ~ key);
      assert(placeholders(catalogs[language][key]) == placeholders(text), language ~ ": " ~ key);
    }
  }
}
