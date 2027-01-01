/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Values of a translation.
module uim.platform.translation.domain.enumerations.translations;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Translation engine.
enum TranslationProvider : string {
  mltr = "mltr", /// SAP multilingual text repository (verified translations)
  machineMt = "machineMt", /// neural machine translation
  companyMltr = "companyMltr", /// company glossary first, then machine translation
  llm = "llm" /// large language model (generative AI hub)
}

/// Rating derived from the quality score.
enum QualityLevel : string {
  excellent = "excellent", /// ≥ 90
  good = "good", /// ≥ 75
  adequate = "adequate", /// ≥ 60
  poor = "poor", /// < 60
  unknown = "unknown" /// not translated yet
}
