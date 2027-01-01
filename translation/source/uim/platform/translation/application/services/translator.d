/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The translation pipeline shared by requests, projects and jobs:
/// glossary protection → provider → glossary restore → quality estimate.
module uim.platform.translation.application.services.translator;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class Translator {
  protected ITranslationProviderGateway gateway;
  protected IGlossaryRepository glossary;
  const TranslationLimits limits;

  this(ITranslationProviderGateway gateway, IGlossaryRepository glossary, TranslationLimits limits) {
    this.gateway = gateway;
    this.glossary = glossary;
    this.limits = limits;
  }

  bool isAvailable(TranslationProvider provider) {
    return gateway.available(provider);
  }

  void requireAvailable(TranslationProvider provider) {
    if (!gateway.available(provider))
      throw TranslationException.ruleViolation("rule.providerUnavailable", cast(string) provider);
  }

  /// The glossary of one language pair, read once for many texts.
  GlossaryEntry[] termsFor(TenantId t, string sourceLanguage, string targetLanguage, string domainName, TranslationProvider provider) {
    return applicableEntries(glossary.findByLanguagePair(t, sourceLanguage, targetLanguage), sourceLanguage, targetLanguage,
      domainName, provider);
  }

  /// Translate one text. maxLength (0 = recommendation of the text type) flags
  /// translations that may be cut off; exceeding an explicit one lowers the quality.
  TranslatedText translate(string text, string sourceLanguage, string targetLanguage, TranslationProvider provider,
    string domainName, TextType textType, long maxLength, const GlossaryEntry[] terms) {
    TranslatedText r;
    r.sourceText = text;
    if (text.strip.length == 0) {
      r.translatedText = text;
      return r;
    }
    auto shielded = protectTerms(text, terms);
    auto engine = gateway.translate(shielded.text, sourceLanguage, targetLanguage, provider, domainName, textType);
    r.translatedText = restoreTerms(engine.text, shielded.targets, r.glossaryHits);
    auto length = r.translatedText.walkLength;
    r.qualityScore = adjustQuality(engine.qualityScore, r.glossaryHits, length, maxLength);
    r.qualityLevel = qualityLevelOf(r.qualityScore);
    auto limit = maxLength > 0 ? maxLength : textTypeInfo(textType).recommendedMaxLength;
    r.verified = engine.verified;
    r.truncationRisk = limit > 0 && length > limit;
    return r;
  }

  /// Translate a document and keep its format and structure. An empty source language is recognized.
  DocumentTranslationResult translateDocument(TenantId t, string content, string contentType, string sourceLanguage,
    string targetLanguage, TranslationProvider provider, string domainName, string encoding = "", long maxCharacters = 0) {
    requireAvailable(provider);
    auto d = openDocument(content, contentType, encoding, targetLanguage,
      maxCharacters > 0 ? min(maxCharacters, limits.maxDocumentLength) : limits.maxDocumentLength);
    if (sourceLanguage.length == 0) {
      sourceLanguage = recognizedLanguage(d.sample);
      requireLanguagePair(sourceLanguage, targetLanguage);
    }
    auto terms = termsFor(t, sourceLanguage, targetLanguage, domainName, provider);
    int[] scores;
    DocumentTranslationResult r;
    r.sourceLanguage = sourceLanguage;
    r.targetLanguage = targetLanguage;
    r.provider = provider;
    r.contentType = contentType.length ? contentType : "text/plain";
    r.characterCount = d.characters;
    r.translatedContent = d.translate((string s) {
      auto part = translate(s, sourceLanguage, targetLanguage, provider, domainName, TextType.documentation, 0, terms);
      scores ~= part.qualityScore;
      r.glossaryHits += part.glossaryHits;
      return part.translatedText;
    });
    r.qualityScore = averageQuality(scores);
    r.qualityLevel = qualityLevelOf(r.qualityScore);
    return r;
  }
}

/// Throws invalid if a text does not tell its language.
string recognizedLanguage(string text) {
  auto language = detectLanguage(text);
  if (language.length == 0)
    throw TranslationException.invalid("error.detection");
  return language;
}
