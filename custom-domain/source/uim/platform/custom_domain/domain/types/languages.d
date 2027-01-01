/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The languages of the user interface and of all messages: the official
/// languages of the NATO members, and Japanese.
module uim.platform.custom_domain.domain.types.languages;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// English is the fallback for missing texts and unknown languages.
enum string fallbackLanguage = "en";

/// Code and name of each language in itself, in the order of the codes.
private immutable string[2][] languageTable = [
  ["bg", "Български"], ["cnr", "Crnogorski"], ["cs", "Čeština"], ["da", "Dansk"], ["de", "Deutsch"], ["el", "Ελληνικά"],
  ["en", "English"], ["es", "Español"], ["et", "Eesti"], ["fi", "Suomi"], ["fr", "Français"], ["hr", "Hrvatski"],
  ["hu", "Magyar"], ["is", "Íslenska"], ["it", "Italiano"], ["ja", "日本語"], ["lb", "Lëtzebuergesch"], ["lt", "Lietuvių"],
  ["lv", "Latviešu"], ["mk", "Македонски"], ["nb", "Norsk bokmål"], ["nl", "Nederlands"], ["pl", "Polski"],
  ["pt", "Português"], ["ro", "Română"], ["sk", "Slovenčina"], ["sl", "Slovenščina"], ["sq", "Shqip"], ["sv", "Svenska"],
  ["tr", "Türkçe"]
];

enum string[] supportedLanguages = () {
  string[] codes;
  foreach (l; languageTable)
    codes ~= l[0];
  return codes;
}();

/// "ja" → "日本語"; unknown codes are returned as they are.
string nativeLanguageName(string code) {
  foreach (l; languageTable)
    if (l[0] == code)
      return l[1];
  return code;
}

/// "de-AT" → "de", "ja_JP" → "ja", "no" → "nb", "" if the language is not supported.
string languageOf(string tag) {
  auto code = tag.strip.toLower.replace("_", "-");
  if (code.startsWith("sr-me") || code.startsWith("sr-latn-me"))
    return "cnr"; // browsers know Montenegrin as Serbian (Montenegro)
  auto end = code.indexOf('-');
  if (end >= 0)
    code = code[0 .. end];
  if (code == "no" || code == "nn")
    code = "nb";
  return supportedLanguages.canFind(code) ? code : "";
}

/// The best supported language of a tag or an Accept-Language header:
/// "xx, en;q=0.4, de;q=0.7" → "de"; nothing supported → fallback.
string normalizeLanguage(string header, string fallback = fallbackLanguage) {
  auto best = fallback;
  double bestQuality = 0;
  foreach (part; header.splitter(",")) {
    auto semicolon = part.indexOf(';');
    auto code = languageOf(semicolon < 0 ? part : part[0 .. semicolon]);
    if (code.length == 0)
      continue;
    double quality = 1;
    if (semicolon >= 0) {
      auto parameter = part[semicolon + 1 .. $].strip;
      if (parameter.startsWith("q="))
        try
          quality = parameter[2 .. $].strip.to!double;
        catch (ConvException)
          quality = 0;
    }
    if (quality > bestQuality) {
      best = code;
      bestQuality = quality;
    }
  }
  return best;
}

///
unittest {
  assert(normalizeLanguage("de-DE,de;q=0.9,en;q=0.8") == "de" && normalizeLanguage("ar-EG, de;q=0.5") == "de");
  assert(normalizeLanguage("ko, en;q=0.4, de;q=0.7") == "de" && normalizeLanguage("de;q=x, en;q=0.1") == "en");
  assert(normalizeLanguage("", "de") == "de" && normalizeLanguage("de_AT") == "de" && normalizeLanguage("ko") == "en");
  assert(normalizeLanguage("de;q=0") == "en" && normalizeLanguage(",;,", "de") == "de" && languageOf("deu") == "");
  assert(languageOf("no") == "nb" && languageOf("nn-NO") == "nb" && languageOf("sr-Latn-ME") == "cnr" && languageOf("ja-JP") == "ja");
  assert(supportedLanguages.length == 30 && nativeLanguageName("ja") == "日本語" && supportedLanguages.dup.isSorted);
}
