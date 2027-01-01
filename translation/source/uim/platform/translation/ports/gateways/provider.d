/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: a translation engine (SAP MLTR, neural MT, LLM via the
/// generative AI hub).
module uim.platform.translation.ports.gateways.provider;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// What an engine returns for one text.
struct ProviderTranslation {
  string text;
  int qualityScore; /// estimate of the engine, 0–100
  bool verified; /// found in a repository of verified translations, not made by a machine
}

interface ITranslationProviderGateway {
  /// Placeholders "⟦n⟧" in the text must be kept unchanged.
  ProviderTranslation translate(string text, string sourceLanguage, string targetLanguage, TranslationProvider provider,
    string domainName, TextType textType);
  /// False if the engine is not configured or reachable.
  bool available(TranslationProvider provider);
}
