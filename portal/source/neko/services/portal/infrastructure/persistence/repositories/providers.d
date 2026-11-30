/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.providers;
// import neko.services.portal.domain.entities.content_provider;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.providers;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class ProviderRepository : TenantRepository!(ContentProvider, ProviderId), IProviderRepository {
// TODO
}
