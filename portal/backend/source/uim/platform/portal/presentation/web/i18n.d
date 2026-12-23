/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translations of the web interface (English, German). The catalogs are
/// data/i18n/<locale>.json, embedded at compile time.
module uim.platform.portal.presentation.web.i18n;

import std.array : replace;
import std.conv : to;
import vibe.data.json : Json, parseJsonString;
import uim.platform.portal.domain;

@safe:

private immutable string[string][Locale] catalogs;

shared static this() @trusted {
  string[string][Locale] c;
  c[Locale.en] = parse(import("i18n/en.json"));
  c[Locale.de] = parse(import("i18n/de.json"));
  catalogs = cast(immutable) c;
}

private string[string] parse(string text) @trusted {
  string[string] result;
  foreach (string key, value; parseJsonString(text))
    result[key] = value.get!string;
  return result;
}

struct Translator {
  Locale locale = Locale.en;

  /// The text for `key`; falls back to English, then to the key itself.
  string t(string key) const {
    if (auto p = key in catalogs[locale])
      return *p;
    if (auto p = key in catalogs[Locale.en])
      return *p;
    return key;
  }

  /// `t(key)` with "{0}", "{1}", … replaced.
  string tf(Args...)(string key, Args args) const {
    auto s = t(key);
    static foreach (i, a; args)
      s = s.replace("{" ~ i.to!string ~ "}", a.to!string);
    return s;
  }

  string code() const {
    return cast(string) locale;
  }
}

/// Pick the language: explicit choice (cookie) → user preference → Accept-Language → default.
Locale resolveLocale(string cookie, string userLocale, string acceptLanguage, string fallback) {
  import std.algorithm : splitter;
  import std.string : strip;

  Locale l;
  if (tryParseLocale(cookie, l) || tryParseLocale(userLocale, l))
    return l;
  foreach (part; acceptLanguage.splitter(','))
    if (tryParseLocale(part.splitter(';').front.strip, l))
      return l;
  return tryParseLocale(fallback, l) ? l : Locale.en;
}

///
unittest {
  auto de = Translator(Locale.de);
  assert(de.t("nav.files") == "Dateien");
  assert(de.tf("dashboard.welcome", "Jo") == "Willkommen, Jo");
  assert(de.t("no.such.key") == "no.such.key");
  assert(resolveLocale("", "", "fr-FR,de;q=0.8,en;q=0.5", "en") == Locale.de);
  assert(resolveLocale("en", "de", "de", "de") == Locale.en);
  assert(resolveLocale("", "", "", "de") == Locale.de);
  // Both catalogs have the same keys
  foreach (k; catalogs[Locale.en].byKey)
    assert(k in catalogs[Locale.de], "missing German text: " ~ k);
  foreach (k; catalogs[Locale.de].byKey)
    assert(k in catalogs[Locale.en], "missing English text: " ~ k);
  // Every right has a label in both languages
  foreach (r; allRights)
    assert(("right." ~ cast(string) r) in catalogs[Locale.de]);
}
