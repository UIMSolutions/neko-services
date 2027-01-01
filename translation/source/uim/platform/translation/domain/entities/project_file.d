/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A file of software whose texts are translated: part of a project of the type file.
module uim.platform.translation.domain.entities.project_file;

import std.path : baseName, dirName, extension, stripExtension;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

struct ProjectFile {
  mixin TenantEntity!ProjectFileId;
  TranslationProjectId projectId;
  string name; /// path and name, unique in the project, e.g. "src/i18n/i18n.properties"
  FileType fileType = FileType.properties;
  string targetPattern; /// path of the translated files, "" = beside the source file
  string content;
  long textCount;

  void validate() const {
    if (projectId.isNull)
      throw TranslationException.invalid("error.required", "@term.project");
    if (!isSafeFilePath(name) || (targetPattern.length && !isSafeFilePath(targetPath("xx"))))
      throw TranslationException.invalid("error.filePath", name);
  }

  /// "src/i18n/i18n.properties" → "src/i18n/i18n_de.properties", or by the pattern
  /// "{sourcePath}/values_{targetLanguage}/{defaultTargetFileName}".
  string targetPath(string language) const {
    auto folder = name.canFind('/') ? name.dirName : "";
    auto file = name.baseName;
    auto defaultName = file.stripExtension ~ "_" ~ language ~ file.extension;
    if (targetPattern.length == 0)
      return (folder.length ? folder ~ "/" : "") ~ defaultName;
    return targetPattern.replace("{sourcePath}", folder).replace("{targetLanguage}", language).replace("{defaultTargetFileName}",
      defaultName).stripLeft("/");
  }
}

///
unittest {
  ProjectFile f;
  f.projectId = TranslationProjectId("p");
  f.name = "src/i18n/i18n.properties";
  f.validate();
  assert(f.targetPath("de") == "src/i18n/i18n_de.properties");
  f.targetPattern = "{sourcePath}/values_{targetLanguage}/{defaultTargetFileName}";
  f.validate();
  assert(f.targetPath("pt-BR") == "src/i18n/values_pt-BR/i18n_pt-BR.properties");
  f.name = "a.json";
  assert(f.targetPath("de") == "values_de/a_de.json");
  f.targetPattern = "../{defaultTargetFileName}";
  assert(failsWith(TranslationErrorKind.invalid, () { f.validate(); }));
  f.targetPattern = "";
  f.name = "/etc/passwd";
  assert(failsWith(TranslationErrorKind.invalid, () { f.validate(); }));
}
