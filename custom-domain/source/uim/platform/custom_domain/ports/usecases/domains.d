/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports of the custom domain resources.
module uim.platform.custom_domain.ports.usecases.domains;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IManageCustomDomains : IManageResource!(CustomDomain, CustomDomainId, CustomDomainInput) {
  CustomDomain activate(TenantId t, CustomDomainId id, const Caller caller);
  CustomDomain deactivate(TenantId t, CustomDomainId id, const Caller caller);
}

interface IManageCertificates : IManageResource!(Certificate, CertificateId, CertificateInput) {
  /// Use the certificate for the domains (names); none: the ones it had before.
  Certificate activate(TenantId t, CertificateId id, const string[] domains, const Caller caller);
  Certificate deactivate(TenantId t, CertificateId id, const Caller caller);
}

interface IManagePrivateKeys : IManageResource!(PrivateKey, PrivateKeyId, PrivateKeyInput) {
}

interface IManageTlsConfigurations : IManageResource!(TlsConfiguration, TlsConfigurationId, TlsConfigurationInput) {
}

interface IManageDomainMappings : IManageResource!(DomainMapping, DomainMappingId, DomainMappingInput) {
}

interface IManageTrustedCertificates : IManageResource!(TrustedCertificate, TrustedCertificateId, TrustedCertificateInput) {
}

interface IManageDnsRecords : IManageResource!(DnsRecord, DnsRecordId, DnsRecordInput) {
}
