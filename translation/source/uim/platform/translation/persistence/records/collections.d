/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Document collections. A record is a JSON object: the audit fields (id,
/// tenantId, createdAt/By, updatedAt/By — timestamps as std time) plus the
/// entity fields under their D names.
module uim.platform.translation.persistence.records.collections;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum Collections : string {
  projects = "th.projects",
  texts = "th.texts",
  files = "th.files",
  glossary = "th.glossary",
  mltrs = "th.mltrs",
  mltrFiles = "th.mltrFiles",
  jobs = "th.jobs",
  tenants = "th.tenants",
  roles = "th.roles",
  users = "th.users",
  logs = "th.logs",
  settings = "th.settings"
}

/// Every collection (offboarding a tenant purges all of them).
enum string[] allCollections = () {
  import std.traits : EnumMembers;

  string[] names;
  foreach (c; EnumMembers!Collections)
    names ~= c;
  return names;
}();
