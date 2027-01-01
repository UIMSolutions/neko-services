/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A company multilingual text repository (company MLTR): own translations that are used again. It is made of
/// uploaded XLIFF files, and has to be activated before projects and requests can name it; every change of its
/// files ends the activation.
module uim.platform.translation.domain.entities.company_mltr;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Most texts of one company MLTR.
enum size_t maxMltrUnits = 200_000;

struct CompanyMltr {
  mixin TenantEntity!CompanyMltrId;
  string name; /// unique in the tenant
  string description;
  MltrStatus status = MltrStatus.draft;
  string sourceLanguage; /// of all files, set by the activation
  string[] targetLanguages; /// set by the activation
  long unitCount; /// translations, set by the activation
  long activatedAt;

  bool isActive() const {
    return status == MltrStatus.active;
  }

  void validate() const {
    requireText(name, "name");
    requireMaxLength(name, 120, "name");
    requireMaxLength(description, 2000, "description");
  }
}

/// A text with its translation.
struct MltrUnit {
  string key;
  string source;
  string target;
  string textType; /// SAP code, e.g. "XMIT"
  string resourceType; /// e.g. "menuitem"
}

/// The content of an uploaded XLIFF file: one language pair.
struct MltrFile {
  mixin TenantEntity!MltrFileId;
  CompanyMltrId mltrId;
  string name; /// file name
  string description;
  string sourceLanguage;
  string targetLanguage;
  string domainName;
  string objectName;
  MltrUnit[] units;

  void validate() const {
    if (mltrId.isNull)
      throw TranslationException.invalid("error.required", "@term.mltr");
    requireText(name, "name");
    requireMaxLength(name, 500, "name");
    requireMaxLength(description, 2000, "description");
    requireLanguagePair(sourceLanguage, targetLanguage);
  }
}

/// The rules of the files of one company MLTR: English or German as the one source language, complete units,
/// a key only once per language, and the same source text and metadata of a key in every file.
void requireConsistent(const MltrFile[] files) {
  size_t units;
  MltrUnit[string] known;
  foreach (i, f; files) {
    if (!["en", "de"].canFind(primaryLanguage(f.sourceLanguage)) || f.sourceLanguage != files[0].sourceLanguage)
      throw TranslationException.ruleViolation("error.xliffSource");
    units += f.units.length;
    if (units > maxMltrUnits)
      throw TranslationException.ruleViolation("error.importSize", maxMltrUnits.to!string);
  }
  bool[string] used;
  foreach (f; files)
    foreach (u; f.units) {
      if (u.key.length == 0 || u.source.length == 0 || u.target.length == 0)
        throw TranslationException.ruleViolation("error.xliffIncomplete", u.key, f.name);
      auto inLanguage = f.targetLanguage ~ "\0" ~ u.key;
      if (inLanguage in used)
        throw TranslationException.ruleViolation("error.xliffDuplicate", u.key, f.targetLanguage);
      used[inLanguage] = true;
      if (auto other = u.key in known) {
        if (other.source != u.source || other.textType != u.textType || other.resourceType != u.resourceType)
          throw TranslationException.ruleViolation("error.xliffMetadata", u.key);
      } else
        known[u.key] = MltrUnit(u.key, u.source, u.target, u.textType, u.resourceType);
    }
}

///
unittest {
  MltrFile de, fr;
  de.sourceLanguage = fr.sourceLanguage = "en";
  de.targetLanguage = "de";
  fr.targetLanguage = "fr";
  de.units = [MltrUnit("exit", "Exit", "Beenden", "XMIT")];
  fr.units = [MltrUnit("exit", "Exit", "Quitter", "XMIT")];
  requireConsistent([de, fr]);
  bool refused(MltrFile a, MltrFile b) {
    return failsWith(TranslationErrorKind.ruleViolation, () { requireConsistent([a, b]); });
  }

  assert(refused(de, de), "the key twice in a language");
  auto other = fr;
  other.units = [MltrUnit("exit", "Leave", "Quitter", "XMIT")];
  assert(refused(de, other));
  other.units = [MltrUnit("exit", "Exit", "Quitter", "XBUT")];
  assert(refused(de, other));
  other.units = [MltrUnit("x", "Exit", "")];
  assert(refused(de, other));
  other = fr;
  other.sourceLanguage = "de";
  assert(refused(de, other));
}
