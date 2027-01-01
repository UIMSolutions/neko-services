/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Computes the key figures of a tenant from the stored resources.
module uim.platform.custom_domain.application.services.statistics;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class StatisticsService : ICustomDomainStatistics {
  protected CustomDomainRepositories repos;
  protected IClock clock;
  protected CustomDomainPolicy policy;

  this(CustomDomainRepositories repos, IClock clock, CustomDomainPolicy policy) {
    this.repos = repos;
    this.clock = clock;
    this.policy = policy;
  }

  CustomDomainStatistics compute(TenantId t) {
    auto now = clock.now;
    CustomDomainStatistics s;
    auto warningDays = repos.settingsOf(t).applyTo(policy).expiryWarningDays;
    s.tenantId = t;
    foreach (d; repos.domains.findAll(t)) {
      s.domains++;
      if (d.isActive)
        s.activeDomains++;
    }
    foreach (c; repos.certificates.findAll(t)) {
      s.certificates++;
      auto status = c.statusAt(now);
      if (status == CertificateStatus.active)
        s.activeCertificates++;
      if (status == CertificateStatus.expired)
        s.expiredCertificates++;
      else if (status == CertificateStatus.active && c.validTo > 0 && c.daysRemaining(now) <= warningDays)
        s.expiringCertificates++;
    }
    foreach (m; repos.mappings.findAll(t)) {
      s.mappings++;
      if (m.status == MappingStatus.active)
        s.activeMappings++;
    }
    foreach (r; repos.dnsRecords.findAll(t)) {
      s.dnsRecords++;
      if (r.validationStatus != DnsValidationStatus.validated)
        s.unverifiedDnsRecords++;
    }
    s.keys = repos.keys.countAll(t);
    s.tlsConfigurations = repos.tlsConfigurations.countAll(t);
    s.trustedCertificates = repos.trustedCertificates.countAll(t);
    if (t.value != policy.providerTenant) {
      auto entry = repos.tenants.findById(TenantId(policy.providerTenant), TenantEntryId(t.value));
      if (!entry.isNull) {
        s.domainQuota = entry.quota.domains;
        s.certificateQuota = entry.quota.certificates;
      }
    }
    s.overallHealth = healthOf(s);
    return s;
  }

  /// No domains: unknown; no active domain or an expired certificate:
  /// critical; some inactive domains or expiring certificates: warning.
  static HealthStatus healthOf(const CustomDomainStatistics s) pure {
    if (s.domains == 0)
      return HealthStatus.unknown;
    if (s.activeDomains == 0 || s.expiredCertificates > 0)
      return HealthStatus.critical;
    return s.activeDomains < s.domains || s.expiringCertificates > 0 ? HealthStatus.warning : HealthStatus.healthy;
  }
}

///
unittest {
  CustomDomainStatistics s;
  assert(StatisticsService.healthOf(s) == HealthStatus.unknown);
  s.domains = 2;
  assert(StatisticsService.healthOf(s) == HealthStatus.critical);
  s.activeDomains = 1;
  assert(StatisticsService.healthOf(s) == HealthStatus.warning);
  s.activeDomains = 2;
  assert(StatisticsService.healthOf(s) == HealthStatus.healthy);
  s.expiredCertificates = 1;
  assert(StatisticsService.healthOf(s) == HealthStatus.critical);
}
