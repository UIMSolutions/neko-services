/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Key pairs, server certificates and trusted (client CA) certificates.
///
/// A key pair is registered with its signing request, or generated here (managed): then the private key
/// is stored encrypted and never answered.
///
/// Certificate lifecycle: create (pending) → upload the chain → activate on
/// domains of the tenant → renew, deactivate. Activating replaces the certificate
/// the domains had before. A chain has to be in order and belong to the key pair, and its
/// names have to cover the domains; whether clients trust its authority is not checked.
module uim.platform.custom_domain.application.usecases.certificates;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class ManagePrivateKeysUseCase : ResourceInteractor!(PrivateKey, PrivateKeyId, PrivateKeyInput), IManagePrivateKeys {
  mixin DomainInteractor!(PrivateKey, PrivateKeyId, "keys", "key");

  protected ICryptography cryptography;
  protected IKeyVault vault;
  private string[string] generated; /// sealed keys of running creations, by context

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    ICryptography cryptography, IKeyVault vault) {
    super(repos, clock, audit, unitOfWork, policy);
    this.cryptography = cryptography;
    this.vault = vault;
  }

  protected override string[] immutableAttributes() {
    return ["subject", "domains", "algorithm", "managed"];
  }

  protected override PrivateKeyInput toInput(const PrivateKey e) {
    return PrivateKeyInput(e.subject, e.domains.dup, cast(string) e.algorithm, cast(string) e.status, e.csrPem, e.publicKeyFingerprint,
      e.managed);
  }

  protected override void fromInput(TenantId t, ref PrivateKey e, PrivateKeyInput i, bool creating, const Caller caller) {
    e.subject = i.subject.strip;
    e.domains = i.domains.map!(d => d.strip.toLower).filter!(d => d.length > 0).array;
    e.algorithm = parseDomainEnumOr(i.algorithm, KeyAlgorithm.rsa2048, "algorithm");
    e.status = parseDomainEnumOr(i.status, KeyStatus.active, "status");
    e.keySize = keySizeOf(e.algorithm);
    e.managed = i.managed;
    auto request = i.csrPem.strip;
    if (request.canFind("PRIVATE KEY"))
      throw CustomDomainException.invalid("error.privateKeyPem");
    if (e.managed) { // the service makes them
      if (creating ? request.length > 0 : request != e.csrPem)
        throw CustomDomainException.invalid("error.immutable", "csrPem", e.subject);
      return;
    }
    if (request.length == 0)
      e.publicKeyFingerprint = i.publicKeyFingerprint.strip;
    else if (request != e.csrPem)
      e.publicKeyFingerprint = cryptography.requestFingerprint(request);
    e.csrPem = request;
  }

  protected override void beforeSave(TenantId t, ref PrivateKey e, bool creating, const string[] changed, const Caller caller) {
    if (!creating || !e.managed)
      return;
    if (!vault.available)
      throw CustomDomainException.ruleViolation("rule.keyStorage");
    auto key = cryptography.generateKey(e.subject, e.domains, e.algorithm);
    e.csrPem = key.csrPem.strip;
    e.publicKeyFingerprint = key.publicKeyFingerprint;
    auto context = keyContext(t, e.id.value);
    generated[context] = vault.seal(key.privateKeyPem, context);
  }

  protected override void afterCreate(TenantId t, ref PrivateKey e, const Caller caller) {
    auto context = keyContext(t, e.id.value);
    auto sealedKey = generated.get(context, "");
    if (sealedKey.length == 0)
      return;
    generated.remove(context);
    KeyMaterial m;
    stampCreated!(KeyMaterial, PrivateKeyId)(m, t, caller.user, e.id.value, e.createdAt);
    m.sealedKey = sealedKey;
    repos.keyMaterial.save(m);
  }

  protected override AuditData beforeRemove(TenantId t, const PrivateKey e, const Caller caller) {
    auto used = repos.certificates.findAll(t).count!(c => c.keyId == e.id);
    if (used > 0)
      throw CustomDomainException.ruleViolation("rule.keyInUse", e.subject, used.to!string);
    repos.keyMaterial.removeById(t, e.id);
    return null;
  }
}

class ManageCertificatesUseCase : ResourceInteractor!(Certificate, CertificateId, CertificateInput), IManageCertificates {
  mixin DomainInteractor!(Certificate, CertificateId, "certificates", "certificate");

  protected ICryptography cryptography;
  protected IManagePrivateKeys keys;

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    ICryptography cryptography, IManagePrivateKeys keys) {
    super(repos, clock, audit, unitOfWork, policy);
    this.cryptography = cryptography;
    this.keys = keys;
  }

  /// A chain that a TLS server can use with the key pair; throws otherwise.
  protected ChainFacts usableChain(const PrivateKey key, string pem) {
    auto facts = cryptography.inspectChain(pem);
    if (!facts.linked)
      throw CustomDomainException.ruleViolation("rule.chainBroken");
    // without a signing request the key pair is only a name: there is nothing to compare
    if (key.csrPem.length && cryptography.requestFingerprint(key.csrPem) != facts.publicKeyFingerprint)
      throw CustomDomainException.ruleViolation("rule.chainForeignKey", key.subject);
    return facts;
  }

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
      auto facts = usableChain(key, pem);
      requireCoverage(facts, e.name, e.activatedDomains); // it is in use there at once
      if (e.status == CertificateStatus.expired)
        e.status = CertificateStatus.pending;
    }
  }

  protected static void requireCoverage(const ChainFacts facts, string name, const string[] domains) {
    foreach (d; domains)
      if (!facts.names.coversDomain(d))
        throw CustomDomainException.ruleViolation("rule.certificateNames", name, d);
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
    requireCoverage(usableChain(required(repos.keys.findById(t, e.keyId), "key", e.keyId.value), e.certificatePem), e.name, names);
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

  Certificate renew(TenantId t, CertificateId id, const Caller caller) {
    auto e = get(t, id, caller);
    authorizeWrite(t, e, caller);
    auto old = required(repos.keys.findById(t, e.keyId), "key", e.keyId.value);
    if (!old.managed)
      throw CustomDomainException.ruleViolation("rule.renewOwnKey", old.subject);
    auto who = Caller(caller.user, caller.scopes.dup, caller.trusted);
    Certificate next;
    batch(() {
      auto key = keys.create(CreateCommand!PrivateKeyInput(t, who, "", Changes!PrivateKeyInput(PrivateKeyInput(old.subject,
          old.domains.dup, cast(string) old.algorithm, "", "", "", true), ["subject", "domains", "algorithm", "managed"])));
      scope (failure)
        keys.remove(t, key.id, who); // stores without transactions
      next = create(CreateCommand!CertificateInput(t, who, "", Changes!CertificateInput(CertificateInput(e.name, key.id.value,
          cast(string) e.type), ["name", "keyId", "type"])));
    });
    auto data = auditData(e);
    data["successor"] = next.id.value;
    emit("certificate.renewed", t, caller.user, id.value, data);
    return next;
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
