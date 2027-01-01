/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: demo data for an empty tenant.
module uim.platform.custom_domain.ports.services.demo_data;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

struct DemoDataResult {
  size_t domains;
  size_t certificates;
  size_t mappings;
  size_t dnsRecords;
}

interface IDemoData {
  /// Domains, a certificate, a mapping and DNS records. Write; refused if the tenant has data.
  DemoDataResult seed(TenantId t, const Caller caller);
}
