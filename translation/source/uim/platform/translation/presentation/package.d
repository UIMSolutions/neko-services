/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving adapters. Web console, REST and OData go through one ODataEngine built from one
/// EDM model (presentation.odata), so REST and OData v4 share
/// validation, scopes, query options and error semantics.
module uim.platform.translation.presentation;

public {
  import uim.platform.translation.presentation.odata;
  import uim.platform.translation.presentation.http;
  version (TranslationHeadless) {
  } else
    import uim.platform.translation.presentation.web;
  import uim.platform.translation.presentation.cli;
  import uim.platform.translation.presentation.rest;
}
