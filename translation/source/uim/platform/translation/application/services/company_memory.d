/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Search in an active company MLTR.
module uim.platform.translation.application.services.company_memory;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

struct MemoryHit {
  string key;
  string text; /// "" = nothing found
  string domainName;
}

/// The content of one company MLTR, read once for many texts.
class CompanyMemory {
  private struct Entry {
    string key, target, domainName, textType;
  }

  private Entry[][string][string] byLanguage; /// target language → source text → translations

  /// Throws if there is no such company MLTR or if it is not active.
  this(TranslationRepositories repos, TenantId t, CompanyMltrId id, string sourceLanguage) {
    auto mltr = required(repos.mltrs.findById(t, id), "mltr", id.value);
    if (!mltr.isActive)
      throw TranslationException.conflict("rule.mltrInactive", mltr.name);
    if (primaryLanguage(mltr.sourceLanguage) != primaryLanguage(sourceLanguage))
      return;
    foreach (f; repos.mltrFiles.findByMltr(t, id))
      foreach (u; f.units)
        byLanguage[f.targetLanguage][u.source] ~= Entry(u.key, u.target, f.domainName, u.textType);
  }

  /// The best translation: of the subject area, then of the text type. maxLength 0 = any length.
  /// keys: only translations of these units; null = all.
  MemoryHit find(string source, string language, string domainName, string textType, long maxLength = 0, const string[] keys = null) {
    Entry best;
    int most = -1;
    foreach (e; entries(source, language)) {
      if ((keys !is null && !keys.canFind(e.key)) || (maxLength > 0 && e.target.walkLength > maxLength))
        continue;
      auto score = (domainName.length && e.domainName.length && domainApplies(e.domainName, domainName) ? 2 : 0)
        + (textType.length && e.textType == textType ? 1 : 0);
      if (score > most) {
        most = score;
        best = e;
      }
    }
    return MemoryHit(best.key, best.target, best.domainName);
  }

  /// The units of a source text that have a certain translation.
  string[] keysOf(string source, string language, string translation) {
    return entries(source, language).filter!(e => e.target.toLower == translation.toLower).map!(e => e.key).array;
  }

  /// "de" also serves "de-AT" and the other way around, if there is nothing closer.
  private Entry[] entries(string source, string language) {
    Entry[] of(string tag) {
      if (auto texts = tag in byLanguage)
        if (auto found = source in *texts)
          return *found;
      return null;
    }

    auto exact = of(language);
    if (exact.length)
      return exact;
    auto primary = primaryLanguage(language);
    auto general = of(primary);
    if (general.length)
      return general;
    foreach (tag; byLanguage.keys.sort)
      if (primaryLanguage(tag) == primary) {
        auto related = of(tag);
        if (related.length)
          return related;
      }
    return null;
  }
}
