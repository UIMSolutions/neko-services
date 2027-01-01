/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Languages of the user interface: the NATO languages and Japanese.
module neko.services.auditlog.presentation.i18n.translator;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;

@safe:

struct Language {
  string code;
  string name;
}

immutable Language[] supportedLanguages = [
  Language("en", "English"), Language("de", "Deutsch"), Language("fr", "Français"), Language("ja", "日本語"),
];

/// Translates texts. The English text is the key, so a missing translation shows English.
struct Translator {
  string language = "en";

  /// Older compilers take Translator("fr") for opCall without this.
  this(string language) {
    this.language = language;
  }

  string opCall(string text) const {
    if (auto found = text in catalog(language))
      return *found;
    return text;
  }

  /// With arguments for the %s placeholders.
  string opCall(Args...)(string text, Args args) const if (Args.length > 0) {
    return format(opCall(text), args);
  }

  /// Translates a message of the application. Details after ": " stay as they are.
  string message(string text) const {
    auto whole = opCall(text);
    if (whole != text)
      return whole;
    auto colon = text.indexOf(": ");
    return colon > 0 ? opCall(text[0 .. colon]) ~ text[colon .. $] : text;
  }

  /// First supported language among: the explicit choice, the Accept-Language header, the default.
  static Translator choose(string wanted, string acceptLanguage, string fallback) {
    foreach (candidate; [wanted] ~ byPreference(acceptLanguage) ~ [fallback]) {
      auto code = candidate.length >= 2 ? candidate[0 .. 2].toLower : "";
      foreach (l; supportedLanguages)
        if (l.code == code)
          return Translator(code);
    }
    return Translator("en");
  }

  private static string[] byPreference(string header) {
    static struct Choice {
      string tag;
      double weight;
    }

    Choice[] choices;
    foreach (part; header.split(",")) {
      auto fields = part.split(";");
      if (fields.length == 0)
        continue;
      double weight = 1;
      if (fields.length > 1 && fields[1].strip.startsWith("q="))
        try
          weight = fields[1].strip[2 .. $].to!double;
        catch (Exception)
          weight = 0;
      choices ~= Choice(fields[0].strip, weight);
    }
    choices.sort!((a, b) => a.weight > b.weight, SwapStrategy.stable);
    return choices.map!(c => c.tag).array;
  }
}

/// Translations of a language; empty for English, which is the source language.
const(string[string]) catalog(string language) {
  static string[string][string] loaded;
  if (auto c = language in loaded)
    return *c;
  string source;
  switch (language) {
  case "de":
    source = import("i18n/de.json");
    break;
  case "fr":
    source = import("i18n/fr.json");
    break;
  case "ja":
    source = import("i18n/ja.json");
    break;
  default:
    return null;
  }
  string[string] entries;
  foreach (string key, Json value; parseJsonString(source).byKeyValue)
    entries[key] = value.get!string;
  loaded[language] = entries;
  return loaded[language];
}
///
unittest {
  assert(Translator.choose("", "es, fr;q=0.5, ja;q=0.9", "en").language == "ja");
  assert(Translator.choose("", "de-DE, en;q=0.5", "en").language == "de");
  assert(Translator.choose("fr", "ja", "en").language == "fr");
  assert(Translator.choose("xx", "", "ja").language == "ja");
  assert(Translator("fr")("No such text") == "No such text");
  assert(Translator("fr").message("Unknown role: x") == "Rôle inconnu: x");
  assert(Translator("de").message("Unknown role: x") == "Unbekannte Rolle: x");
}
