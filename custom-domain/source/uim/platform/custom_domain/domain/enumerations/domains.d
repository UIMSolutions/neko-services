/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Values of custom domains, keys, certificates, TLS configurations, route mappings and DNS records.
module uim.platform.custom_domain.domain.enumerations.domains;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

enum DomainStatus : string {
  pending = "pending",
  active = "active",
  inactive = "inactive",
  error = "error",
  deactivated = "deactivated"
}

enum DomainEnvironment : string {
  cloudFoundry = "cloudFoundry",
  kyma = "kyma",
  neo = "neo"
}

enum KeyAlgorithm : string {
  rsa2048 = "rsa2048",
  rsa4096 = "rsa4096",
  ecdsaP256 = "ecdsaP256",
  ecdsaP384 = "ecdsaP384"
}

enum KeyStatus : string {
  active = "active",
  inactive = "inactive",
  deleted = "deleted"
}

enum CertificateStatus : string {
  pending = "pending",
  active = "active",
  expired = "expired",
  revoked = "revoked",
  deactivated = "deactivated"
}

enum CertificateType : string {
  standard = "standard",
  wildcard = "wildcard",
  multiDomain = "multiDomain"
}

/// Ordered from the oldest to the newest.
enum TlsProtocolVersion : string {
  tls1_0 = "tls1_0",
  tls1_1 = "tls1_1",
  tls1_2 = "tls1_2",
  tls1_3 = "tls1_3"
}

enum MappingStatus : string {
  active = "active",
  inactive = "inactive",
  pending = "pending",
  error = "error"
}

enum MappingType : string {
  applicationRoute = "applicationRoute",
  saasRoute = "saasRoute",
  staticRoute = "staticRoute"
}

enum TrustedCertificateStatus : string {
  active = "active",
  inactive = "inactive",
  expired = "expired"
}

enum ClientAuthMode : string {
  required = "required",
  optional = "optional",
  disabled = "disabled"
}

enum DnsRecordType : string {
  aRecord = "aRecord",
  aaaaRecord = "aaaaRecord",
  cnameRecord = "cnameRecord",
  txtRecord = "txtRecord",
  mxRecord = "mxRecord"
}

enum DnsValidationStatus : string {
  pending = "pending",
  validated = "validated",
  failed = "failed",
  expired = "expired"
}

enum HealthStatus : string {
  healthy = "healthy",
  warning = "warning",
  critical = "critical",
  unknown = "unknown"
}

/// The key size (bits) of an algorithm.
long keySizeOf(KeyAlgorithm a) pure {
  final switch (a) {
  case KeyAlgorithm.rsa2048:
    return 2048;
  case KeyAlgorithm.rsa4096:
    return 4096;
  case KeyAlgorithm.ecdsaP256:
    return 256;
  case KeyAlgorithm.ecdsaP384:
    return 384;
  }
}

///
unittest {
  assert(keySizeOf(KeyAlgorithm.rsa4096) == 4096 && keySizeOf(KeyAlgorithm.ecdsaP256) == 256);
  assert(parseDomainEnum!DomainStatus("ACTIVE") == DomainStatus.active);
  assert(TlsProtocolVersion.tls1_2 < TlsProtocolVersion.tls1_3, "the values sort by age");
}
