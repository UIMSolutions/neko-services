/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Short texts of software, translated by the first source that knows them: the company MLTR, the repository of
/// verified translations, and then a machine. Nothing is stored.
module uim.platform.translation.application.usecases.software;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class TranslateSoftwareUseCase : TranslationInteractor, ITranslateSoftware {
  protected Translator translator;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    Translator translator) {
    super(repos, clock, audit, unitOfWork, policy);
    this.translator = translator;
  }

  UnitResult[] translate(SoftwareRequest r) {
    r.caller.require(writeScope);
    auto limits = policyOf(r.tenantId).limits;
    if (r.units.length == 0)
      throw TranslationException.invalid("error.required", "units");
    if (r.units.length > limits.maxBatchSize)
      throw TranslationException.invalid("error.tooManyTexts", limits.maxBatchSize.to!string);
    foreach (u; r.units) {
      requireText(u.value, "sourceText");
      if (u.value.walkLength > limits.maxTextLength)
        throw TranslationException.invalid("error.tooLong", "@field.sourceText", limits.maxTextLength.to!string);
      requireRange(u.maxLength, 0, 1_000_000, "maxLength");
    }
    requireRange(r.minQuality, 0, 100, "quality");
    auto source = languageOfSapCode(r.sourceLanguage);
    requireLanguage(source, "sourceLanguage");
    string[] targets = r.targetLanguages.dup;
    if (targets.length == 0)
      targets = translationLanguages.map!(l => cast() l.id).filter!(l => l != primaryLanguage(source)).array;
    foreach (l; targets)
      requireLanguagePair(source, languageOfSapCode(l));
    auto domainName = r.domainName.strip.toUpper;

    auto memory = r.companyMltrId.length ? new CompanyMemory(repos, r.tenantId, CompanyMltrId(r.companyMltrId), source) : null;
    auto machine = limits.defaultProvider == TranslationProvider.llm ? TranslationProvider.llm : TranslationProvider.machineMt;
    if (r.enableMachine)
      translator.requireAvailable(machine);

    GlossaryEntry[][string] terms;
    foreach (l; targets)
      terms[l] = translator.termsFor(r.tenantId, source, languageOfSapCode(l), domainName, TranslationProvider.mltr);

    UnitResult[] results;
    foreach (u; r.units) {
      auto type = textTypeOfCode(u.textType);
      UnitResult result = {unit: u};

      /// A verified translation, or "".
      string verified(string language, const GlossaryEntry[] glossary, out int quality) {
        if (!translator.isAvailable(TranslationProvider.mltr))
          return "";
        auto x = translator.translate(u.value, source, language, TranslationProvider.mltr, domainName, type, u.maxLength, glossary);
        quality = x.qualityScore;
        return x.verified && fits(x.translatedText, u) ? x.translatedText : "";
      }

      // the translation into one language selects those into the others
      const(string)[] keys;
      bool mltrMatches = true;
      if (u.searchValue.length) {
        auto language = languageOfSapCode(u.searchLanguage);
        requireLanguage(language, "targetLanguage");
        int ignored;
        keys = memory is null ? [] : memory.keysOf(u.value, language, u.searchValue);
        mltrMatches = verified(language, null, ignored).toLower == u.searchValue.toLower;
        if (keys is null)
          keys = [""]; // no unit: null would mean any
      }

      foreach (requested; targets) {
        auto language = languageOfSapCode(requested);
        UnitTranslation found = {language: requested};
        if (memory !is null) {
          auto hit = memory.find(u.value, language, domainName, u.textType, u.maxLength, keys);
          if (hit.text.length) {
            found.value = hit.text;
            found.source = TranslationSource.companyMltr;
            found.qualityIndex = companyMltrQuality;
            result.domainName = hit.domainName;
          }
        }
        if (found.value.length == 0 && mltrMatches) {
          found.value = verified(language, terms[requested], found.qualityIndex);
          found.source = TranslationSource.mltr;
        }
        if (found.value.length == 0 && r.enableMachine && u.searchValue.length == 0) {
          auto x = translator.translate(u.value, source, language, machine, domainName, type, u.maxLength, terms[requested]);
          if (fits(x.translatedText, u))
            found.value = x.translatedText;
          found.source = TranslationSource.machine;
          found.qualityIndex = machineQuality;
        }
        if (found.value.length == 0 || found.qualityIndex < r.minQuality)
          continue;
        if (r.statsOnly)
          found.value = "";
        result.translations ~= found;
      }
      if (result.domainName.length == 0 && !isDomainGroup(domainName))
        result.domainName = domainName;
      results ~= result;
    }
    return results;
  }

  private static bool fits(string text, const SoftwareUnit u) {
    return u.maxLength == 0 || text.walkLength <= u.maxLength;
  }
}
