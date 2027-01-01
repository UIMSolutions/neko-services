/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Maps a route of the custom domain to the standard route of an application.
module uim.platform.custom_domain.domain.entities.domain_mapping;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct DomainMapping {
  mixin TenantEntity!DomainMappingId;

  CustomDomainId customDomainId;
  string standardRoute; /// e.g. "shop.cfapps.eu10.hana.ondemand.com"
  string customRoute; /// the domain or a sub domain of it
  MappingType mappingType = MappingType.applicationRoute;
  MappingStatus status = MappingStatus.active;
  string applicationName;
  string organizationId;
  string spaceId;

  @property string name() const {
    return customRoute;
  }

  void validate() const {
    requireId(id.value, "id");
    requireText(customDomainId.value, "customDomainId");
    requireRoute(standardRoute, "standardRoute");
    requireRoute(customRoute, "customRoute");
    requireMaxLength(applicationName, 256, "applicationName");
  }
}
