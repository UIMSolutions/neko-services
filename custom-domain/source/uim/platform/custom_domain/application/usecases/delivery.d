/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Certificates with their private keys for the server that terminates TLS.
module uim.platform.custom_domain.application.usecases.delivery;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

/// What a sealed private key belongs to: it cannot be moved to another tenant or key pair.
string keyContext(TenantId t, string keyId) {
  return t.value ~ "/" ~ keyId;
}

class DeliverCertificatesUseCase : CustomDomainInteractor, IDeliverCertificates {
  protected IKeyVault vault;

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    IKeyVault vault) {
    super(repos, clock, audit, unitOfWork, policy);
    this.vault = vault;
  }

  TlsBundle[] bundles(TenantId t, const Caller caller) {
    caller.require(adminScope);
    auto trusted = repos.trustedCertificates.findAll(t);
    TlsBundle[] all;
    foreach (d; repos.domains.findAll(t)) {
      if (!d.isActive || d.activeCertificateId.isNull)
        continue;
      auto certificate = repos.certificates.findById(t, d.activeCertificateId);
      if (certificate.isNull || certificate.certificatePem.length == 0)
        continue;
      TlsBundle b;
      b.domainName = d.domainName;
      b.certificatePem = certificate.certificatePem;
      auto material = repos.keyMaterial.findById(t, certificate.keyId);
      if (!material.isNull) {
        if (!vault.available)
          throw CustomDomainException.ruleViolation("rule.keyStorage");
        b.privateKeyPem = vault.open(material.sealedKey, keyContext(t, certificate.keyId.value));
        emit("key.delivered", t, caller.user, certificate.keyId.value, ["domain": d.domainName]);
      }
      if (d.clientAuthEnabled)
        b.clientCaPem = trusted.filter!(c => c.customDomainId == d.id && c.authMode != ClientAuthMode.disabled
            && c.statusAt(now) == TrustedCertificateStatus.active).map!(c => c.certificatePem.strip ~ "\n").join;
      all ~= b;
    }
    return all;
  }
}
