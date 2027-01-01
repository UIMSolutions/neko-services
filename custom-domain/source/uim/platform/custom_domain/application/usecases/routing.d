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
}
