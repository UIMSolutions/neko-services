/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Document collections. A record is a flat JSON object: the audit fields
/// (id, tenantId, createdAt/By, updatedAt/By — timestamps as std time) plus
/// the entity fields under their D names.
module uim.platform.custom_domain.persistence.records.collections;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum Collections : string {
  domains = "cd.domains",
  keys = "cd.keys",
  keyMaterial = "cd.keyMaterial",
  certificates = "cd.certificates",
  tlsConfigurations = "cd.tlsConfigurations",
  mappings = "cd.mappings",
  trustedCertificates = "cd.trustedCertificates",
  dnsRecords = "cd.dnsRecords",
  tenants = "cd.tenants",
  roles = "cd.roles",
  users = "cd.users",
  logs = "cd.logs",
  settings = "cd.settings"
}

/// Every collection (offboarding a tenant purges all of them).
enum string[] allCollections = () {
  import std.traits : EnumMembers;

  string[] names;
  foreach (c; EnumMembers!Collections)
    names ~= c;
  return names;
}();
