/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.providers;
// import neko.services.portal.domain.entities.content_provider;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — content provider persistence.
interface IProviderRepository : ITenantRepository!(ContentProvider, ProviderId) {

  bool existsByName(string name);
  ContentProvider findByName(string name);
  void removeByName(string name);

  size_t countByType(TenantId tenantId, ProviderType type);
  ContentProvider[] findByType(TenantId tenantId, ProviderType type);
  void removeByType(TenantId tenantId, ProviderType type);

}
