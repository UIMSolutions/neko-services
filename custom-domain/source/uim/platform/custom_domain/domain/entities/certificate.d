/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A server certificate of the tenant. The attributes from subjectDn on are
/// read from the uploaded chain (domain.services.x509).
module uim.platform.custom_domain.domain.entities.certificate;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct Certificate {
  mixin TenantEntity!CertificateId;

  string name;
  PrivateKeyId keyId;
  CertificateType type = CertificateType.standard;
  CertificateStatus status = CertificateStatus.pending;
  string certificatePem;
  string subjectDn;
  string issuerDn;
  string serialNumber;
  string fingerprint; /// SHA-256
  long validFrom;
  long validTo;
  string[] activatedDomains; /// domain names
  long activatedAt;

  /// The status at a time: an active certificate expires by itself.
  CertificateStatus statusAt(long now) const {
    return validTo > 0 && validTo <= now && (status == CertificateStatus.active || status == CertificateStatus.pending)
      ? CertificateStatus.expired : status;
  }

  /// Whole days until the end of the validity (negative: expired).
  long daysRemaining(long now) const {
    return (validTo - now) / hnsecsPerDayL;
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
    requireText(name, "name");
    requireMaxLength(name, 256, "name");
  }
}

///
unittest {
  Certificate c;
  c.status = CertificateStatus.active;
  c.validTo = plusDays(0, 10);
  assert(c.statusAt(plusDays(0, 9)) == CertificateStatus.active && c.statusAt(plusDays(0, 10)) == CertificateStatus.expired);
  assert(c.daysRemaining(plusDays(0, 3)) == 7);
}
