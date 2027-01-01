/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// All repositories (passed to the interactors as one bundle).
module uim.platform.custom_domain.ports.repositories.bundle;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

struct CustomDomainRepositories {
  IEntityRepository!(CustomDomain, CustomDomainId) domains;
  IEntityRepository!(PrivateKey, PrivateKeyId) keys;
  IEntityRepository!(KeyMaterial, PrivateKeyId) keyMaterial;
  IEntityRepository!(Certificate, CertificateId) certificates;
  IEntityRepository!(TlsConfiguration, TlsConfigurationId) tlsConfigurations;
  IEntityRepository!(DomainMapping, DomainMappingId) mappings;
  IEntityRepository!(TrustedCertificate, TrustedCertificateId) trustedCertificates;
  IEntityRepository!(DnsRecord, DnsRecordId) dnsRecords;
  ITenantEntryRepository tenants;
  IRoleRepository roles;
  IUserAccountRepository users;
  ILogEntryRepository logs;
  IEntityRepository!(TenantSettings, TenantSettingsId) settings;

  /// The settings of a tenant, empty if it has none.
  TenantSettings settingsOf(TenantId t) {
    return settings.findById(t, TenantSettingsId(settingsId));
  }
}
