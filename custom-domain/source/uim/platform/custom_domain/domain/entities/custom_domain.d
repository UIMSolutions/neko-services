/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A custom domain of the tenant with its certificate and TLS configuration.
module uim.platform.custom_domain.domain.entities.custom_domain;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct CustomDomain {
  mixin TenantEntity!CustomDomainId;

  string domainName; /// unique over all tenants (lower case)
  DomainStatus status = DomainStatus.pending;
  DomainEnvironment environment = DomainEnvironment.cloudFoundry;
  string organizationId;
  string spaceId;
  CertificateId activeCertificateId; /// set by activating a certificate
  TlsConfigurationId tlsConfigurationId;
  bool isShared;
  string sharedWithOrgs;
  bool clientAuthEnabled;

  @property string name() const {
    return domainName;
  }

  bool isActive() const {
    return status == DomainStatus.active;
  }

  void validate() const {
    requireId(id.value, "id");
    requireDomainName(domainName);
    requireMaxLength(organizationId, 256, "organizationId");
    requireMaxLength(spaceId, 256, "spaceId");
    requireMaxLength(sharedWithOrgs, 2000, "sharedWithOrgs");
  }
}

///
unittest {
  CustomDomain d;
  d.id = CustomDomainId("d");
  d.domainName = "shop";
  assert(failsWith(CustomDomainErrorKind.invalid, () { d.validate(); }));
  d.domainName = "shop.example.com";
  d.validate();
  assert(!d.isActive);
}
