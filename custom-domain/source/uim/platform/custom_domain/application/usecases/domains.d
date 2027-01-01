/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Custom domains and TLS configurations.
///
/// A domain name belongs to one tenant: a second registration is refused,
/// also from another tenant. Domains with route mappings cannot be deleted;
/// their DNS records and trusted certificates go with them.
module uim.platform.custom_domain.application.usecases.domains;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

/// Constructor and identity of a resource interactor with the Write scope.
mixin template DomainInteractor(TEntity, TId, string storeName, string termKey) {
  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  protected override IEntityRepository!(TEntity, TId) store() {
    return __traits(getMember, repos, storeName);
  }

  protected override string term() {
    return termKey;
  }

  protected override string eventPrefix() {
    return termKey;
  }

  protected override string requiredScope() {
    return writeScope;
  }
}

class ManageCustomDomainsUseCase : ResourceInteractor!(CustomDomain, CustomDomainId, CustomDomainInput), IManageCustomDomains {
  mixin DomainInteractor!(CustomDomain, CustomDomainId, "domains", "domain");

  protected override string[] immutableAttributes() {
    return ["domainName"];
  }

  protected override CustomDomainInput toInput(const CustomDomain e) {
    return CustomDomainInput(e.domainName, cast(string) e.environment, e.organizationId, e.spaceId,
      e.tlsConfigurationId.value, e.isShared, e.sharedWithOrgs, e.clientAuthEnabled);
  }

  protected override void fromInput(TenantId t, ref CustomDomain e, CustomDomainInput i, bool creating, const Caller caller) {
    e.domainName = i.domainName.strip.toLower;
    e.environment = parseDomainEnumOr(i.environment, DomainEnvironment.cloudFoundry, "environment");
    e.organizationId = i.organizationId.strip;
    e.spaceId = i.spaceId.strip;
    e.tlsConfigurationId = TlsConfigurationId(i.tlsConfigurationId.strip);
    e.isShared = i.isShared;
    e.sharedWithOrgs = i.sharedWithOrgs.strip;
    e.clientAuthEnabled = i.clientAuthEnabled;
    if (!e.tlsConfigurationId.isNull)
      required(repos.tlsConfigurations.findById(t, e.tlsConfigurationId), "tls", e.tlsConfigurationId.value);
  }

  protected override void beforeSave(TenantId t, ref CustomDomain e, bool creating, const string[] changed, const Caller caller) {
    if (!creating)
      return;
    if (repos.domains.findAll(t).any!(d => d.domainName == e.domainName))
      throw CustomDomainException.exists("domain", e.domainName);
    auto limit = tenantQuotaOf(t).domains;
    if (TenantQuota.exceeded(limit, repos.domains.countAll(t)))
      throw CustomDomainException.ruleViolation("rule.quotaDomains", t.value, limit.to!string);
    auto provider = TenantId(policy.providerTenant);
    auto others = provider ~ repos.tenants.findAll(provider).map!(e => TenantId(e.id.value)).array;
    foreach (other; others)
      if (other != t && repos.domains.findAll(other).any!(d => d.domainName == e.domainName))
        throw CustomDomainException.conflict("rule.domainTaken", e.domainName); // does not tell by whom
  }

  protected override AuditData beforeRemove(TenantId t, const CustomDomain e, const Caller caller) {
    auto mapped = repos.mappings.findAll(t).count!(m => m.customDomainId == e.id);
    if (mapped > 0)
      throw CustomDomainException.ruleViolation("rule.domainInUse", e.domainName, mapped.to!string);
    size_t records, trusted;
    foreach (r; repos.dnsRecords.findAll(t))
      if (r.customDomainId == e.id && repos.dnsRecords.removeById(t, r.id))
        records++;
    foreach (c; repos.trustedCertificates.findAll(t))
      if (c.customDomainId == e.id && repos.trustedCertificates.removeById(t, c.id))
        trusted++;
    foreach (c; repos.certificates.findAll(t)) {
      if (!c.activatedDomains.canFind(e.domainName))
        continue;
      c.activatedDomains = c.activatedDomains.filter!(d => d != e.domainName).array;
      repos.certificates.save(c);
    }
    return ["dnsRecords": records.to!string, "trustedCertificates": trusted.to!string];
  }

  CustomDomain activate(TenantId t, CustomDomainId id, const Caller caller) {
    return change(t, id, DomainStatus.active, "domain.activated", caller);
  }

  CustomDomain deactivate(TenantId t, CustomDomainId id, const Caller caller) {
    return change(t, id, DomainStatus.deactivated, "domain.deactivated", caller);
  }

  protected CustomDomain change(TenantId t, CustomDomainId id, DomainStatus status, string event, const Caller caller) {
    auto e = get(t, id, caller);
    authorizeWrite(t, e, caller);
    if (e.status == status)
      return e;
    e.status = status;
    stampUpdated(e, caller.user, now);
    repos.domains.save(e);
    emit(event, t, caller.user, id.value, auditData(e));
    return e;
  }
}

class ManageTlsConfigurationsUseCase : ResourceInteractor!(TlsConfiguration, TlsConfigurationId, TlsConfigurationInput),
IManageTlsConfigurations {
  mixin DomainInteractor!(TlsConfiguration, TlsConfigurationId, "tlsConfigurations", "tls");

  protected override TlsConfigurationInput toInput(const TlsConfiguration e) {
    return TlsConfigurationInput(e.name, e.description, cast(string) e.minProtocolVersion, cast(string) e.maxProtocolVersion,
      e.cipherSuites.dup, e.http2Enabled, e.hstsEnabled, e.hstsMaxAge, e.hstsIncludeSubDomains);
  }

  protected override void fromInput(TenantId t, ref TlsConfiguration e, TlsConfigurationInput i, bool creating, const Caller caller) {
    e.name = i.name.strip;
    e.description = i.description.strip;
    e.minProtocolVersion = parseDomainEnumOr(i.minProtocolVersion, TlsProtocolVersion.tls1_2, "minProtocolVersion");
    e.maxProtocolVersion = parseDomainEnumOr(i.maxProtocolVersion, TlsProtocolVersion.tls1_3, "maxProtocolVersion");
    e.cipherSuites = i.cipherSuites.map!(c => c.strip).filter!(c => c.length > 0).array;
    e.http2Enabled = i.http2Enabled;
    e.hstsEnabled = i.hstsEnabled;
    e.hstsMaxAge = i.hstsMaxAge;
    e.hstsIncludeSubDomains = i.hstsIncludeSubDomains;
  }

  protected override AuditData beforeRemove(TenantId t, const TlsConfiguration e, const Caller caller) {
    auto used = repos.domains.findAll(t).count!(d => d.tlsConfigurationId == e.id);
    if (used > 0)
      throw CustomDomainException.ruleViolation("rule.tlsInUse", e.name, used.to!string);
    return null;
  }
}
