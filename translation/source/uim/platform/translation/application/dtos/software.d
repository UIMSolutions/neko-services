/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translation of software: requests with company MLTR, quality index and length, and the files of projects.
module uim.platform.translation.application.dtos.software;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// A text to translate.
struct SoftwareUnit {
  string key; /// returned as it is
  string value;
  string textType; /// SAP code, e.g. "XFLD"
  long maxLength; /// 0 = unlimited
  string searchLanguage; /// only translations that are searchValue in this language …
  string searchValue; /// … e.g. "Abbrechen" and not "Stornieren" for "Cancel"
}

struct SoftwareRequest {
  TenantId tenantId;
  Caller caller;
  string sourceLanguage = "en";
  string[] targetLanguages; /// none = all
  string domainName; /// subject area or group
  string companyMltrId;
  bool enableMachine = true; /// machine translation of what no repository knows
  int minQuality;
  bool statsOnly; /// a simulation: provider and quality, but no texts
  SoftwareUnit[] units;
}

/// Where a translation comes from, in the order of the search. The numbers are those of SAP.
enum TranslationSource {
  companyMltr = 5,
  mltr = 0,
  machine = 1
}

struct UnitTranslation {
  string language;
  string value;
  TranslationSource source;
  int qualityIndex; /// 0–100
}

struct UnitResult {
  SoftwareUnit unit;
  string domainName; /// of the translation that was found
  UnitTranslation[] translations; /// languages without a translation are missing
}

/// Quality index of a company MLTR, of a machine and of texts that had to be cut.
enum int companyMltrQuality = 99;
enum int machineQuality = 25; /// ditto
enum int truncatedQuality = 1; /// ditto

struct UploadFile {
  TenantId tenantId;
  Caller caller;
  string projectId;
  string name; /// with the path in the software
  string targetPattern;
  immutable(ubyte)[] data;
}
