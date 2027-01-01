/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Key figures of a tenant (the dashboard).
module uim.platform.custom_domain.application.dtos.statistics;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct CustomDomainStatistics {
  TenantId tenantId;
  size_t domains;
  size_t activeDomains;
  size_t certificates;
  size_t activeCertificates;
  size_t expiringCertificates; /// within the warning period, not yet expired
  size_t expiredCertificates;
  size_t keys;
  size_t tlsConfigurations;
  size_t mappings;
  size_t activeMappings;
  size_t trustedCertificates;
  size_t dnsRecords;
  size_t unverifiedDnsRecords; /// pending or failed
  long domainQuota; /// 0 = unlimited
  long certificateQuota;
  HealthStatus overallHealth = HealthStatus.unknown;
}
