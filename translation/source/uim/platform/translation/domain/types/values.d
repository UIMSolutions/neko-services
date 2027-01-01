/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Value objects embedded in the aggregates (OData complex types) and the
/// reference data of the service (languages, domains, text types).
module uim.platform.translation.domain.types.values;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// The translation of a project text into one target language.
struct TextTranslation {
  string language; /// BCP-47 tag, e.g. "de"
  string text;
  TranslationProvider provider = TranslationProvider.machineMt;
  int qualityScore; /// 0–100
  int glossaryHits; /// glossary terms enforced in this translation
  bool reviewed; /// confirmed by a person
  long translatedAt; /// std time
  bool postEdited; /// the post-editing is finished
}

/// The translation into `language` (TextTranslation.init if missing).
TextTranslation translationFor(const TextTranslation[] translations, string language) pure {
  foreach (t; translations)
    if (t.language == language)
      return t;
  return TextTranslation.init;
}

/// Insert or replace the translation into t.language.
TextTranslation[] withTranslation(const TextTranslation[] translations, TextTranslation t) pure {
  auto result = translations.dup;
  foreach (ref existing; result)
    if (existing.language == t.language) {
      existing = t;
      return result;
    }
  return result ~ t;
}

/// A language texts can be translated from and into (reference data).
struct Language {
  string id; /// BCP-47 primary tag, e.g. "de"
  string name; /// English name
  string nativeName;
  bool rightToLeft;
}

/// A translation domain (subject area that selects terminology).
struct TranslationDomain {
  string id; /// e.g. "FI"
  string name; /// e.g. "Finance"
}

/// A text type: what kind of software text is translated.
struct TextTypeInfo {
  string id; /// TextType value, e.g. "uiText"
  string name;
  string description;
  int recommendedMaxLength; /// 0 = no recommendation
}

/// Limits of the translation requests (configured per deployment).
struct TranslationLimits {
  size_t maxTextLength = 5000; /// characters of one text of a request
  size_t maxBatchSize = 100; /// texts of one request
  size_t maxDocumentLength = 1_000_000; /// characters of a document
  TranslationProvider defaultProvider = TranslationProvider.machineMt; /// if a request names none
}

///
unittest {
  const list = [TextTranslation("de", "Speichern"), TextTranslation("fr", "Enregistrer")];
  assert(translationFor(list, "fr").text == "Enregistrer" && translationFor(list, "es").language.length == 0);
  assert(withTranslation(list, TextTranslation("de", "Sichern")).length == 2);
  assert(translationFor(withTranslation(list, TextTranslation("es", "Guardar")), "es").text == "Guardar");
}
