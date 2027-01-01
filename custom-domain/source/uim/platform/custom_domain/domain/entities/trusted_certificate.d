/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A CA certificate whose clients are trusted (mutual TLS) on a custom domain.
module uim.platform.custom_domain.domain.entities.trusted_certificate;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct TrustedCertificate {
  mixin TenantEntity!TrustedCertificateId;

  CustomDomainId customDomainId;
  string certificatePem;
  string subjectDn;
  string issuerDn;
  string serialNumber;
  string fingerprint;
  TrustedCertificateStatus status = TrustedCertificateStatus.active;
  ClientAuthMode authMode = ClientAuthMode.required;
  long validFrom;
  long validTo;

  @property string name() const {
    return subjectDn;
  }

  TrustedCertificateStatus statusAt(long now) const {
    return validTo > 0 && validTo <= now ? TrustedCertificateStatus.expired : status;
  }

  void applyChain(string pem) {
    auto x = readCertificate(pem, "certificatePem");
    certificatePem = pem;
    subjectDn = x.subject;
    issuerDn = x.issuer;
    serialNumber = x.serialNumber;
    fingerprint = x.fingerprint;
    validFrom = x.validFrom;
    validTo = x.validTo;
  }

  void validate() const {
    requireId(id.value, "id");
    requireText(customDomainId.value, "customDomainId");
    requireText(certificatePem, "certificatePem");
  }
}
