/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Key pairs, server certificates and trusted (client CA) certificates.
///
/// Certificate lifecycle: create (pending) → upload the chain → activate on
/// domains of the tenant → deactivate. Activating replaces the certificate
/// the domains had before.
module uim.platform.custom_domain.application.usecases.certificates;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class ManagePrivateKeysUseCase : ResourceInteractor!(PrivateKey, PrivateKeyId, PrivateKeyInput), IManagePrivateKeys {
  mixin DomainInteractor!(PrivateKey, PrivateKeyId, "keys", "key");

  protected override string[] immutableAttributes() {
    return ["subject", "domains", "algorithm"];
  }

  protected override PrivateKeyInput toInput(const PrivateKey e) {
    return PrivateKeyInput(e.subject, e.domains.dup, cast(string) e.algorithm, cast(string) e.status, e.csrPem, e.publicKeyFingerprint);
  }

  protected override void fromInput(TenantId t, ref PrivateKey e, PrivateKeyInput i, bool creating, const Caller caller) {
    e.subject = i.subject.strip;
    e.domains = i.domains.map!(d => d.strip.toLower).filter!(d => d.length > 0).array;
    e.algorithm = parseDomainEnumOr(i.algorithm, KeyAlgorithm.rsa2048, "algorithm");
    e.status = parseDomainEnumOr(i.status, KeyStatus.active, "status");
    e.keySize = keySizeOf(e.algorithm);
    e.csrPem = i.csrPem.strip;
    e.publicKeyFingerprint = i.publicKeyFingerprint.strip;
  }

  protected override AuditData beforeRemove(TenantId t, const PrivateKey e, const Caller caller) {
    auto used = repos.certificates.findAll(t).count!(c => c.keyId == e.id);
    if (used > 0)
      throw CustomDomainException.ruleViolation("rule.keyInUse", e.subject, used.to!string);
    return null;
  }
}

class ManageCertificatesUseCase : ResourceInteractor!(Certificate, CertificateId, CertificateInput), IManageCertificates {
  mixin DomainInteractor!(Certificate, CertificateId, "certificates", "certificate");

  protected override string[] immutableAttributes() {
    return ["keyId"];
  }

  protected override CertificateInput toInput(const Certificate e) {
    return CertificateInput(e.name, e.keyId.value, cast(string) e.type, e.certificatePem);
  }

  protected override void fromInput(TenantId t, ref Certificate e, CertificateInput i, bool creating, const Caller caller) {
    e.keyId = PrivateKeyId(i.keyId.strip);
    requireText(e.keyId.value, "keyId");
    auto key = required(repos.keys.findById(t, e.keyId), "key", e.keyId.value);
    e.name = i.name.strip.length ? i.name.strip : key.subject;
    e.type = parseDomainEnumOr(i.type, CertificateType.standard, "type");
    auto pem = i.certificatePem.strip;
    if (pem.length == 0 && e.certificatePem.length)
      throw CustomDomainException.invalid("error.required", "@field.certificatePem"); // a chain is replaced, not removed
    if (pem.length && pem != e.certificatePem) {
      e.applyChain(pem);
      if (e.status == CertificateStatus.expired)
        e.status = CertificateStatus.pending;
    }
  }

  protected override void beforeSave(TenantId t, ref Certificate e, bool creating, const string[] changed, const Caller caller) {
    auto limit = tenantQuotaOf(t).certificates;
    if (creating && TenantQuota.exceeded(limit, repos.certificates.countAll(t)))
      throw CustomDomainException.ruleViolation("rule.quotaCertificates", t.value, limit.to!string);
  }

  protected override AuditData beforeRemove(TenantId t, const Certificate e, const Caller caller) {
    if (e.status == CertificateStatus.active && e.activatedDomains.length)
      throw CustomDomainException.ruleViolation("rule.certificateActive", e.name, e.activatedDomains.join(", "));
    return null;
  }

  Certificate activate(TenantId t, CertificateId id, const string[] domains, const Caller caller) {
    auto e = get(t, id, caller);
    authorizeWrite(t, e, caller);
    if (e.certificatePem.length == 0)
      throw CustomDomainException.ruleViolation("rule.certificateNoChain", e.name);
    auto at = now;
    if (e.status == CertificateStatus.revoked || e.validTo <= at)
      throw CustomDomainException.ruleViolation("rule.certificateUnusable", e.name);
    string[] names;
    foreach (d; domains.length ? domains : e.activatedDomains) {
      auto name = d.strip.toLower;
      if (name.length && !names.canFind(name))
        names ~= name;
    }
    if (names.length == 0)
      throw CustomDomainException.invalid("error.required", "@field.domains");
    auto all = repos.domains.findAll(t);
    foreach (name; names)
      if (!all.any!(d => d.domainName == name))
        throw CustomDomainException.notFound("domain", name);
    e.status = CertificateStatus.active;
    e.activatedDomains = names;
    e.activatedAt = at;
    stampUpdated(e, caller.user, at);
    batch(() {
      foreach (other; repos.certificates.findAll(t)) { // one certificate per domain
        if (other.id == e.id || !other.activatedDomains.any!(d => names.canFind(d)))
          continue;
        other.activatedDomains = other.activatedDomains.filter!(d => !names.canFind(d)).array;
        if (other.activatedDomains.length == 0 && other.status == CertificateStatus.active)
          other.status = CertificateStatus.deactivated;
        repos.certificates.save(other);
      }
      foreach (d; all) {
        auto wanted = names.canFind(d.domainName) ? e.id : d.activeCertificateId == e.id ? CertificateId.init
          : d.activeCertificateId;
        if (wanted == d.activeCertificateId)
          continue;
        d.activeCertificateId = wanted;
        stampUpdated(d, caller.user, at);
        repos.domains.save(d);
      }
      repos.certificates.save(e);
    });
    auto data = auditData(e);
    data["domains"] = names.join(", ");
    emit("certificate.activated", t, caller.user, id.value, data);
    return e;
  }

  Certificate deactivate(TenantId t, CertificateId id, const Caller caller) {
    auto e = get(t, id, caller);
    authorizeWrite(t, e, caller);
    auto at = now;
    e.status = CertificateStatus.deactivated;
    e.activatedDomains = null;
    stampUpdated(e, caller.user, at);
    batch(() {
      foreach (d; repos.domains.findAll(t)) {
        if (d.activeCertificateId != e.id)
          continue;
        d.activeCertificateId = CertificateId.init;
        stampUpdated(d, caller.user, at);
        repos.domains.save(d);
      }
      repos.certificates.save(e);
    });
    emit("certificate.deactivated", t, caller.user, id.value, auditData(e));
    return e;
  }
}

class ManageTrustedCertificatesUseCase : ResourceInteractor!(TrustedCertificate, TrustedCertificateId, TrustedCertificateInput),
IManageTrustedCertificates {
  mixin DomainInteractor!(TrustedCertificate, TrustedCertificateId, "trustedCertificates", "trusted");

  protected override string[] immutableAttributes() {
    return ["customDomainId"];
  }

  protected override TrustedCertificateInput toInput(const TrustedCertificate e) {
    return TrustedCertificateInput(e.customDomainId.value, e.certificatePem, cast(string) e.authMode, cast(string) e.status);
  }

  protected override void fromInput(TenantId t, ref TrustedCertificate e, TrustedCertificateInput i, bool creating, const Caller caller) {
    e.customDomainId = CustomDomainId(i.customDomainId.strip);
    requireText(e.customDomainId.value, "customDomainId");
    required(repos.domains.findById(t, e.customDomainId), "domain", e.customDomainId.value);
    e.authMode = parseDomainEnumOr(i.authMode, ClientAuthMode.required, "authMode");
    e.status = parseDomainEnumOr(i.status, TrustedCertificateStatus.active, "status");
    requireText(i.certificatePem, "certificatePem");
    if (i.certificatePem.strip != e.certificatePem)
      e.applyChain(i.certificatePem.strip);
  }
}
