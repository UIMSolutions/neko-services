/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The storages and where they find their data.
module uim.platform.custom_domain.ports.storages.settings;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

enum string[] storageKinds = ["memory", "file", "sqlite", "postgres", "mongodb"];

/// Where the selected storage finds its data.
struct StorageSettings {
  string kind = "memory";
  string dataFile;
  string sqliteFile;
  string postgresUrl;
  string mongoUri;
  string mongoDatabase;
}
