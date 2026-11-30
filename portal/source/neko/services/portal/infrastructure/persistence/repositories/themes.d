/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.themes;
// import neko.services.portal.domain.entities.theme;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.themes;
import neko.services.portal;

mixin(ShowModule!());

@safe:
class ThemeRepository : TenantRepository!(Theme, ThemeId), IThemeRepository {

  bool existsDefault(TenantId tenantId) {
    return findByTenant(tenantId).any!(t => t.isDefault);
  }

  Theme findDefault(TenantId tenantId) {
    foreach (t; findByTenant(tenantId)) {
      if (t.tenantId == tenantId && t.isDefault)
        return t;
    }

    return Theme.init;
  }

}
