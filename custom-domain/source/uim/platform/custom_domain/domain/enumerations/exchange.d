/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.custom_domain.domain.enumerations.exchange;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// Formats of export and import.
enum DataFormat : string {
  json = "json",
  yaml = "yaml",
  csv = "csv" /// one resource
}

/// By the extension of a file name; JSON for every other one.
DataFormat formatOfFile(string name) {
  auto lower = name.toLower;
  return lower.endsWith(".csv") ? DataFormat.csv : lower.endsWith(".yaml") || lower.endsWith(".yml") ? DataFormat.yaml : DataFormat.json;
}

///
unittest {
  assert(formatOfFile("A.CSV") == DataFormat.csv && formatOfFile("a.yml") == DataFormat.yaml && formatOfFile("-") == DataFormat.json);
}

/// The resources of export and import, in the order of the import: references first.
enum string[] exchangedResources = [
    "tls-configurations", "domains", "keys", "certificates", "mappings", "trusted-certificates", "dns-records"
  ];
