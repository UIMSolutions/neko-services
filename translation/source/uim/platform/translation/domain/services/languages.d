/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Language tags (BCP-47) and the languages texts can be translated from and
/// into: those of all NATO countries, Japanese and further ones. (The languages
/// of the user interface are domain.types.languages.)
module uim.platform.translation.domain.services.languages;

import std.ascii : isAlpha;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// By primary subtag, in alphabetical order.
immutable Language[] translationLanguages = [
  Language("af", "Afrikaans", "Afrikaans"), Language("ar", "Arabic", "العربية", true),
  Language("bg", "Bulgarian", "Български"), Language("bn", "Bengali", "বাংলা"),
  Language("ca", "Catalan", "Català"), Language("cnr", "Montenegrin", "Crnogorski"), Language("cs", "Czech", "Čeština"),
  Language("da", "Danish", "Dansk"), Language("de", "German", "Deutsch"),
  Language("el", "Greek", "Ελληνικά"), Language("en", "English", "English"),
  Language("es", "Spanish", "Español"), Language("et", "Estonian", "Eesti"),
  Language("eu", "Basque", "Euskara"), Language("fa", "Persian", "فارسی", true),
  Language("fi", "Finnish", "Suomi"), Language("fr", "French", "Français"),
  Language("gl", "Galician", "Galego"), Language("he", "Hebrew", "עברית", true),
  Language("hi", "Hindi", "हिन्दी"), Language("hr", "Croatian", "Hrvatski"),
  Language("hu", "Hungarian", "Magyar"), Language("id", "Indonesian", "Bahasa Indonesia"),
  Language("is", "Icelandic", "Íslenska"), Language("it", "Italian", "Italiano"), Language("ja", "Japanese", "日本語"),
  Language("ko", "Korean", "한국어"), Language("lb", "Luxembourgish", "Lëtzebuergesch"), Language("lt", "Lithuanian", "Lietuvių"),
  Language("lv", "Latvian", "Latviešu"), Language("mk", "Macedonian", "Македонски"), Language("ms", "Malay", "Bahasa Melayu"),
  Language("nb", "Norwegian Bokmål", "Norsk bokmål"), Language("nl", "Dutch", "Nederlands"),
  Language("pl", "Polish", "Polski"), Language("pt", "Portuguese", "Português"),
  Language("ro", "Romanian", "Română"), Language("ru", "Russian", "Русский"),
  Language("sk", "Slovak", "Slovenčina"), Language("sl", "Slovenian", "Slovenščina"),
  Language("sq", "Albanian", "Shqip"), Language("sv", "Swedish", "Svenska"), Language("sw", "Swahili", "Kiswahili"),
  Language("th", "Thai", "ไทย"), Language("tr", "Turkish", "Türkçe"),
  Language("uk", "Ukrainian", "Українська"), Language("ur", "Urdu", "اردو", true),
  Language("vi", "Vietnamese", "Tiếng Việt"), Language("zh", "Chinese", "中文"),
];

/// Canonical form of a language tag: "DE" → "de", "de_de" → "de-DE",
/// "zh-hant-tw" → "zh-Hant-TW". Invalid tags are returned trimmed.
string normalizeLanguage(string tag) {
  auto parts = tag.strip.replace("_", "-").split("-");
  if (parts.length == 0 || parts[0].length == 0)
    return "";
  string[] result = [parts[0].toLower];
  foreach (p; parts[1 .. $]) {
    if (p.length == 2 && p[0].isAlpha)
      result ~= p.toUpper; // region
    else if (p.length == 4)
      result ~= p[0 .. 1].toUpper ~ p[1 .. $].toLower; // script
    else
      result ~= p.toLower;
  }
  return result.join("-");
}

/// The primary subtag ("de-CH" → "de").
string primaryLanguage(string tag) {
  auto t = normalizeLanguage(tag);
  auto dash = t.indexOf('-');
  return dash < 0 ? t : t[0 .. dash];
}

/// The catalogue entry of a tag (Language.init if it is not in the catalogue).
Language translationLanguageOf(string tag) {
  auto primary = primaryLanguage(tag);
  foreach (l; translationLanguages)
    if (l.id == primary)
      return l;
  return Language.init;
}

bool isTranslationLanguage(string tag) {
  import std.ascii : isAlphaNum;

  return tag.length > 0 && tag.length <= 35 && tag.all!(c => c < 128 && (isAlphaNum(c) || c == '-')) && translationLanguageOf(tag).id.length > 0;
}

/// Throw invalid unless the (normalized) tag can be translated. field: catalog key.
void requireLanguage(string tag, string field) {
  requireText(tag, field);
  if (!isTranslationLanguage(tag))
    throw TranslationException.invalid("error.language", "@field." ~ field, tag);
}

/// Both languages are known and different.
void requireLanguagePair(string sourceLanguage, string targetLanguage) {
  requireLanguage(sourceLanguage, "sourceLanguage");
  requireLanguage(targetLanguage, "targetLanguage");
  if (sourceLanguage == targetLanguage)
    throw TranslationException.invalid("error.sameLanguage", sourceLanguage);
}

/// The target languages of a project: at least one, known, unique and
/// different from the source language.
void requireTargetLanguages(string sourceLanguage, const string[] targets) {
  requireLanguage(sourceLanguage, "sourceLanguage");
  if (targets.length == 0)
    throw TranslationException.invalid("error.required", "@field.targetLanguages");
  foreach (i, t; targets) {
    requireLanguagePair(sourceLanguage, t);
    if (targets[0 .. i].canFind(t))
      throw TranslationException.invalid("error.exists", "@field.targetLanguage", t);
  }
}

///
unittest {
  assert(normalizeLanguage(" DE ") == "de" && normalizeLanguage("de_ch") == "de-CH" && normalizeLanguage("") == "");
  assert(normalizeLanguage("zh-hant-tw") == "zh-Hant-TW" && primaryLanguage("pt-BR") == "pt");
  assert(isTranslationLanguage("pt-BR") && !isTranslationLanguage("xx") && !isTranslationLanguage("de-<b>"));
  assert(translationLanguageOf("ar").rightToLeft);
  requireTargetLanguages("en", ["de", "fr"]);
  foreach (wrong; [["de", "de"], ["en"], ["klingon"], []])
    assert(failsWith(TranslationErrorKind.invalid, () { requireTargetLanguages("en", wrong); }));
  // every language of the user interface can be translated, too
  foreach (code; supportedLanguages)
    assert(isTranslationLanguage(code), code);
}
