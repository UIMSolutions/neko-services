/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Results of the translation.
module uim.platform.translation.application.dtos.results;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

struct TranslatedText {
  string sourceText;
  string translatedText;
  int qualityScore;
  QualityLevel qualityLevel = QualityLevel.unknown;
  int glossaryHits;
  bool truncationRisk; /// longer than the text type or maxLength allows
  bool verified; /// from a repository of verified translations
}

struct TranslateTextsResult {
  string sourceLanguage;
  string targetLanguage;
  TranslationProvider provider;
  string domainName;
  TextType textType;
  int count;
  int averageQuality;
  int glossaryHits;
  TranslatedText[] translations;
}

struct DocumentTranslationResult {
  string sourceLanguage;
  string targetLanguage;
  TranslationProvider provider;
  string contentType;
  string translatedContent;
  long characterCount;
  int qualityScore;
  QualityLevel qualityLevel = QualityLevel.unknown;
  int glossaryHits;
}

/// Outcome of a run of pending jobs.
struct JobRunReport {
  int processed;
  int completed;
  int failed;
  string[] messages;
}

struct ProviderInfo {
  string id; /// TranslationProvider value
  string name;
  string description;
  bool available;
}
