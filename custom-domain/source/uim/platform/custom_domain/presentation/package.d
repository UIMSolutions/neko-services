/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving adapters. Web console, REST and OData go through one ODataEngine built from one
/// EDM model (presentation.odata), so REST and OData v4 share
/// validation, scopes, query options and error semantics.
module uim.platform.custom_domain.presentation;

public {
  import uim.platform.custom_domain.presentation.odata;
  import uim.platform.custom_domain.presentation.http;
  version (CustomDomainHeadless) {
  } else
    import uim.platform.custom_domain.presentation.web;
  import uim.platform.custom_domain.presentation.cli;
  import uim.platform.custom_domain.presentation.rest;
}
