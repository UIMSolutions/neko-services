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
    r.truncationRisk = limit > 0 && length > limit;
    return r;
  }

  /// Translate a document and keep its structure: of JSON the string values,
  /// of .properties the values, of every other type line by line.
  DocumentTranslationResult translateDocument(TenantId t, string content, string contentType, string sourceLanguage,
    string targetLanguage, TranslationProvider provider, string domainName) @trusted {
    requireAvailable(provider);
    auto characters = content.walkLength;
    if (characters > limits.maxDocumentLength)
      throw TranslationException.invalid("error.tooLong", "@field.content", limits.maxDocumentLength.to!string);
    auto terms = termsFor(t, sourceLanguage, targetLanguage, domainName, provider);
    int[] scores;
    DocumentTranslationResult r;
    string one(string s) @safe {
      auto part = translate(s, sourceLanguage, targetLanguage, provider, domainName, TextType.documentation, 0, terms);
      scores ~= part.qualityScore;
      r.glossaryHits += part.glossaryHits;
      return part.translatedText;
    }

    r.sourceLanguage = sourceLanguage;
    r.targetLanguage = targetLanguage;
    r.provider = provider;
    r.contentType = contentType.length ? contentType : "text/plain";
    r.characterCount = characters;
    auto type = r.contentType.toLower;
    if (type.canFind("json")) {
      r.translatedContent = translateJsonText(content, &one);
    } else if (type.canFind("properties"))
      r.translatedContent = content.split("\n").map!((line) {
        auto trimmed = line.strip;
        auto eq = line.indexOf('=');
        return trimmed.length == 0 || trimmed[0] == '#' || trimmed[0] == '!' || eq < 0 ? line
          : line[0 .. eq + 1] ~ one(line[eq + 1 .. $]);
      }).join("\n");
    else
      r.translatedContent = content.split("\n").map!(line => one(line)).join("\n");
    r.qualityScore = averageQuality(scores);
    r.qualityLevel = qualityLevelOf(r.qualityScore);
    return r;
  }
}
