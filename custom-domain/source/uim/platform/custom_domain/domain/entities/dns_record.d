/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A DNS record that verifies or routes a custom domain.
module uim.platform.custom_domain.domain.entities.dns_record;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct DnsRecord {
  mixin TenantEntity!DnsRecordId;

  CustomDomainId customDomainId;
  DnsRecordType recordType = DnsRecordType.cnameRecord;
  string hostname;
  string value;
  long ttl = 3600;
  DnsValidationStatus validationStatus = DnsValidationStatus.pending;
  long lastValidatedAt;

  @property string name() const {
    return hostname;
  }

  void validate() const {
    requireId(id.value, "id");
    requireText(customDomainId.value, "customDomainId");
    requireText(hostname, "hostname");
    requireMaxLength(hostname, 253, "hostname");
    requireText(value, "value");
    requireMaxLength(value, 4096, "value");
    requireRange(ttl, 60, 604_800, "ttl");
    if (recordType == DnsRecordType.aRecord && !isIpv4(value))
      throw CustomDomainException.invalid("error.invalidIp", value);
  }
}

///
unittest {
  DnsRecord r;
  r.id = DnsRecordId("r");
  r.customDomainId = CustomDomainId("d");
  r.hostname = "www.example.com";
  r.value = "app.example.net";
  r.validate();
  r.recordType = DnsRecordType.aRecord;
  assert(failsWith(CustomDomainErrorKind.invalid, () { r.validate(); }));
  r.value = "192.0.2.10";
  r.validate();
}
