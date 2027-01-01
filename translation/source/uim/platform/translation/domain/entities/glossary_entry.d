/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// An entry of the company glossary: the preferred translation of a term.
/// Mandatory entries are enforced with every provider, the others with the
/// provider companyMltr only.
module uim.platform.translation.domain.entities.glossary_entry;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

struct GlossaryEntry {
  mixin TenantEntity!GlossaryEntryId;
  string sourceLanguage;
  string targetLanguage;
  string sourceTerm;
  string targetTerm;
  string domainName; /// "" = every subject area
  string context;
  bool mandatory;
  bool caseSensitive;

  /// "invoice (en→de)"
  @property string name() const {
    return sourceTerm ~ " (" ~ sourceLanguage ~ "→" ~ targetLanguage ~ ")";
  }

  void validate() const {
    requireLanguagePair(sourceLanguage, targetLanguage);
    requireText(sourceTerm, "sourceTerm");
    requireText(targetTerm, "targetTerm");
    requireMaxLength(sourceTerm, 200, "sourceTerm");
    requireMaxLength(targetTerm, 200, "targetTerm");
    requireMaxLength(context, 2000, "context");
    requireDomain(domainName);
  }

  /// Is it an entry for the same term, language pair and subject area?
  bool competesWith(const GlossaryEntry other) const {
    return sourceLanguage == other.sourceLanguage && targetLanguage == other.targetLanguage
      && domainName == other.domainName && sourceTerm.toLower == other.sourceTerm.toLower;
  }
}

///
unittest {
  GlossaryEntry e;
  e.sourceLanguage = "en";
  e.targetLanguage = "de";
  e.sourceTerm = "invoice";
  e.targetTerm = "Faktura";
  e.validate();
  assert(e.name == "invoice (en→de)");
  GlossaryEntry other = e;
  other.sourceTerm = "Invoice";
  assert(e.competesWith(other));
  other.domainName = "FI";
  assert(!e.competesWith(other));
  other.targetLanguage = "en";
  assert(failsWith(TranslationErrorKind.invalid, () { other.validate(); }));
}
