/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.themes;
// import neko.services.portal.domain.entities.theme;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — theme persistence.
interface IThemeRepository : ITenantRepository!(Theme, ThemeId) {

  bool existsDefault(TenantId tenantId);
  Theme findDefault(TenantId tenantId);
  void removeDefault(TenantId tenantId);
  
}
