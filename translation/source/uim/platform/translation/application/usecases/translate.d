/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translation of texts and documents without storing anything.
module uim.platform.translation.application.usecases.translate;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class TranslateUseCase : TranslationInteractor, ITranslate {
  protected Translator translator;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    Translator translator) {
    super(repos, clock, audit, unitOfWork, policy);
    this.translator = translator;
  }

  private TranslationProvider providerOf(TenantId t, string name) {
    return parseDomainEnumOr!TranslationProvider(name, policyOf(t).limits.defaultProvider, "provider");
  }

  TranslateTextsResult translateTexts(TranslateTextsRequest r) {
    r.caller.require(writeScope);
    auto limits = policy.limits;
    if (r.texts.length == 0)
      throw TranslationException.invalid("error.required", "@field.sourceText");
    if (r.texts.length > limits.maxBatchSize)
      throw TranslationException.invalid("error.tooManyTexts", limits.maxBatchSize.to!string);
    foreach (x; r.texts)
      if (x.walkLength > limits.maxTextLength)
        throw TranslationException.invalid("error.tooLong", "@field.sourceText", limits.maxTextLength.to!string);

    TranslateTextsResult result;
    result.sourceLanguage = normalizeLanguage(r.sourceLanguage);
    result.targetLanguage = normalizeLanguage(r.targetLanguage);
    requireLanguagePair(result.sourceLanguage, result.targetLanguage);
    result.provider = providerOf(r.tenantId, r.provider);
    result.domainName = r.domainName.strip.toUpper;
    requireDomain(result.domainName);
    result.textType = parseDomainEnumOr!TextType(r.textType, TextType.uiText, "textType");
    translator.requireAvailable(result.provider);

    auto terms = translator.termsFor(r.tenantId, result.sourceLanguage, result.targetLanguage, result.domainName, result.provider);
    foreach (x; r.texts) {
      result.translations ~= translator.translate(x, result.sourceLanguage, result.targetLanguage, result.provider, result.domainName,
        result.textType, 0, terms);
      result.glossaryHits += result.translations[$ - 1].glossaryHits;
    }
    result.count = cast(int) result.translations.length;
    result.averageQuality = averageQuality(result.translations.map!(x => x.qualityScore).array);
    return result;
  }

  DocumentTranslationResult translateDocument(TranslateDocumentRequest r) {
    r.caller.require(writeScope);
    requireText(r.content, "content");
    auto source = normalizeLanguage(r.sourceLanguage), target = normalizeLanguage(r.targetLanguage);
    completeLanguages(r.content, r.contentType, r.encoding, source, target);
    if (source.length)
      requireLanguagePair(source, target);
    else
      requireLanguage(target, "targetLanguage");
    auto domainName = r.domainName.strip.toUpper;
    requireDomain(domainName);
    return translator.translateDocument(r.tenantId, r.content, r.contentType, source, target, providerOf(r.tenantId, r.provider), domainName,
      r.encoding, r.maxCharacters);
  }
}
