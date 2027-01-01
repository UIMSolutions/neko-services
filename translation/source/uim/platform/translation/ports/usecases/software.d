/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports of the software translation: company MLTRs, files of projects, and the translation of texts
/// with the repositories first. Reading needs the scope Read, everything else Write.
module uim.platform.translation.ports.usecases.software;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface IManageCompanyMltrs : IManageResource!(CompanyMltr, CompanyMltrId, CompanyMltrInput) {
  MltrFile[] files(TenantId t, CompanyMltrId id, const Caller caller);
  /// An XLIFF 1.2 text. It replaces a file of the same name. The company MLTR has to be activated again.
  MltrFile[] addFile(TenantId t, CompanyMltrId id, string name, string description, string content, const Caller caller);
  void removeFile(TenantId t, CompanyMltrId id, MltrFileId file, const Caller caller);
  /// Check all files together and offer the translations.
  CompanyMltr activate(TenantId t, CompanyMltrId id, const Caller caller);
}

interface IManageProjectFiles {
  ProjectFile[] list(TenantId t, TranslationProjectId project, const Caller caller);
  /// A file of the same name is replaced: translations of unchanged texts stay.
  ProjectFile upload(UploadFile file);
  void remove(TenantId t, TranslationProjectId project, ProjectFileId file, const Caller caller);
  /// Translate the missing texts of a file (none = all files) in the background.
  TranslationJob execute(TenantId t, TranslationProjectId project, ProjectFileId file, const Caller caller);
  /// A ZIP archive with the translated files, one per language.
  immutable(ubyte)[] download(TenantId t, TranslationProjectId project, ProjectFileId file, const string[] languages, const Caller caller);
}

interface ITranslateSoftware {
  UnitResult[] translate(SoftwareRequest r);
}
