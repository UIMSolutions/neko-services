/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Reference data: languages, subject areas, text types and providers.
module uim.platform.translation.application.services.catalog;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class TranslationCatalogService : ITranslationCatalog {
  protected ITranslationProviderGateway gateway;

  this(ITranslationProviderGateway gateway) {
    this.gateway = gateway;
  }

  Language[] languages() {
    return translationLanguages.dup;
  }

  TranslationDomain[] domains() {
    return translationDomains.dup;
  }

  TextTypeInfo[] textTypes() {
    return uim.platform.translation.domain.services.catalogs.textTypes.dup;
  }

  ProviderInfo[] providers() {
    ProviderInfo info(TranslationProvider p, string name, string description) {
      return ProviderInfo(p, name, description, gateway.available(p));
    }

    return [
      info(TranslationProvider.mltr, "SAP MLTR", "Multilingual text repository: verified translations of SAP terminology"),
      info(TranslationProvider.machineMt, "Neural MT", "Neural machine translation"),
      info(TranslationProvider.companyMltr, "Company MLTR", "Company glossary first (optional entries applied), then machine translation"),
      info(TranslationProvider.llm, "LLM", "Large language model via the generative AI hub"),
    ];
  }
}
