/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The company glossary: a term is unique per language pair and subject area.
module uim.platform.translation.application.usecases.glossary;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageGlossaryUseCase : ResourceInteractor!(GlossaryEntry, GlossaryEntryId, GlossaryEntryInput), IManageGlossary {
  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  protected override IEntityRepository!(GlossaryEntry, GlossaryEntryId) store() {
    return repos.glossary;
  }

  protected override string term() {
    return "glossary";
  }

  protected override string eventPrefix() {
    return "glossary";
  }

  protected override string requiredScope() {
    return writeScope;
  }

  protected override GlossaryEntryInput toInput(const GlossaryEntry e) {
    return GlossaryEntryInput(e.sourceLanguage, e.targetLanguage, e.sourceTerm, e.targetTerm, e.domainName, e.context, e.mandatory,
      e.caseSensitive);
  }

  protected override void fromInput(TenantId t, ref GlossaryEntry e, GlossaryEntryInput i, bool creating, const Caller caller) {
    e.sourceLanguage = normalizeLanguage(i.sourceLanguage);
    e.targetLanguage = normalizeLanguage(i.targetLanguage);
    e.sourceTerm = i.sourceTerm.strip;
    e.targetTerm = i.targetTerm.strip;
    e.domainName = i.domainName.strip.toUpper;
    e.context = i.context.strip;
    e.mandatory = i.mandatory;
    e.caseSensitive = i.caseSensitive;
  }

  protected override void beforeSave(TenantId t, ref GlossaryEntry e, bool creating, const string[] changed, const Caller caller) {
    if (repos.glossary.findByLanguagePair(t, e.sourceLanguage, e.targetLanguage).any!(x => x.id != e.id && x.competesWith(e)))
      throw TranslationException.exists("glossary", e.name);
  }
}
