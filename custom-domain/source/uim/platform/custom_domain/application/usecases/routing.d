/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Route mappings and DNS records of custom domains.
module uim.platform.custom_domain.application.usecases.routing;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class ManageDomainMappingsUseCase : ResourceInteractor!(DomainMapping, DomainMappingId, DomainMappingInput), IManageDomainMappings {
  mixin DomainInteractor!(DomainMapping, DomainMappingId, "mappings", "mapping");

  protected override string[] immutableAttributes() {
    return ["customDomainId"];
  }

  protected override DomainMappingInput toInput(const DomainMapping e) {
    return DomainMappingInput(e.customDomainId.value, e.standardRoute, e.customRoute, cast(string) e.mappingType,
      cast(string) e.status, e.applicationName, e.organizationId, e.spaceId);
  }

  protected override void fromInput(TenantId t, ref DomainMapping e, DomainMappingInput i, bool creating, const Caller caller) {
    e.customDomainId = CustomDomainId(i.customDomainId.strip);
    e.standardRoute = i.standardRoute.strip;
    e.customRoute = i.customRoute.strip;
    e.mappingType = parseDomainEnumOr(i.mappingType, MappingType.applicationRoute, "mappingType");
    e.status = parseDomainEnumOr(i.status, MappingStatus.active, "status");
    e.applicationName = i.applicationName.strip;
    e.organizationId = i.organizationId.strip;
    e.spaceId = i.spaceId.strip;
  }

  protected override void beforeSave(TenantId t, ref DomainMapping e, bool creating, const string[] changed, const Caller caller) {
    auto domain = required(repos.domains.findById(t, e.customDomainId), "domain", e.customDomainId.value);
    auto slash = e.customRoute.indexOf('/');
    auto host = (slash < 0 ? e.customRoute : e.customRoute[0 .. slash]).toLower;
    if (!host.belongsToDomain(domain.domainName))
      throw CustomDomainException.ruleViolation("rule.routeOutside", e.customRoute, domain.domainName);
    if (repos.mappings.findAll(t).any!(m => m.id != e.id && m.customRoute.toLower == e.customRoute.toLower))
      throw CustomDomainException.conflict("rule.routeMapped", e.customRoute);
  }
}

class ManageDnsRecordsUseCase : ResourceInteractor!(DnsRecord, DnsRecordId, DnsRecordInput), IManageDnsRecords {
  mixin DomainInteractor!(DnsRecord, DnsRecordId, "dnsRecords", "dns");

  protected IDnsResolver resolver;

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    IDnsResolver resolver) {
    super(repos, clock, audit, unitOfWork, policy);
    this.resolver = resolver;
  }

  protected override string[] immutableAttributes() {
    return ["customDomainId"];
  }

  protected override DnsRecordInput toInput(const DnsRecord e) {
    return DnsRecordInput(e.customDomainId.value, cast(string) e.recordType, e.hostname, e.value, e.ttl,
      cast(string) e.validationStatus);
  }

  protected override void fromInput(TenantId t, ref DnsRecord e, DnsRecordInput i, bool creating, const Caller caller) {
    auto before = e.validationStatus;
    e.customDomainId = CustomDomainId(i.customDomainId.strip);
    requireText(e.customDomainId.value, "customDomainId");
    required(repos.domains.findById(t, e.customDomainId), "domain", e.customDomainId.value);
    e.recordType = parseDomainEnumOr(i.recordType, DnsRecordType.cnameRecord, "recordType");
    e.hostname = i.hostname.strip.toLower;
    e.value = i.value.strip;
    e.ttl = i.ttl;
    e.validationStatus = parseDomainEnumOr(i.validationStatus, DnsValidationStatus.pending, "validationStatus");
    if (e.validationStatus == DnsValidationStatus.validated && (creating || before != e.validationStatus))
      e.lastValidatedAt = now;
  }

  /// A changed record has to be validated again.
  protected override void beforeSave(TenantId t, ref DnsRecord e, bool creating, const string[] changed, const Caller caller) {
    if (!creating && !changed.canFind("validationStatus") && ["recordType", "hostname", "value"].any!(n => changed.canFind(n)))
      e.validationStatus = DnsValidationStatus.pending;
  }

  DnsRecord check(TenantId t, DnsRecordId id, const Caller caller) {
    auto asked = get(t, id, caller);
    authorizeWrite(t, asked, caller);
    string[] answers;
    try
      answers = resolver.lookup(asked.hostname, asked.recordType);
    catch (Exception) // no answer says nothing about the record
      throw CustomDomainException.ruleViolation("rule.dnsUnavailable");
    auto e = get(t, id, caller); // the answer took time: others may have changed the record
    if (e.recordType != asked.recordType || e.hostname != asked.hostname || e.value != asked.value)
      return e;
    auto valid = dnsAnswersMatch(e.recordType, e.value, answers);
    e.validationStatus = valid ? DnsValidationStatus.validated : DnsValidationStatus.failed;
    if (valid)
      e.lastValidatedAt = now;
    stampUpdated(e, caller.user, now);
    repos.dnsRecords.save(e);
    auto data = auditData(e);
    data["answers"] = answers.join(", ");
    emit(valid ? "dns.validated" : "dns.failed", t, caller.user, id.value, data);
    return e;
  }
}
