/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.types;

import uim.foundation.core.datatypes.identifiers.typed : StringId;

@safe:
/// Unique identifier type aliases for type safety.
alias SiteId = StringId!"PortalSite";

alias PageId = StringId!"PortalPage";

alias SectionId = StringId!"PortalSection";

alias TileId = StringId!"PortalTile";

alias CatalogId = StringId!"PortalCatalog";

alias GroupId = StringId!"PortalGroup";

alias RoleId = StringId!"PortalRole";

alias ProviderId = StringId!"PortalProvider";

alias ThemeId = StringId!"PortalTheme";

alias MenuItemId = StringId!"PortalMenuItem";

alias TranslationId = StringId!"PortalTranslation";

@safe unittest {
  import std.exception : assertThrown;
  static assert(!is(SiteId == PageId));
  import uim.service.domain.types.ids.tenant : TenantId;
  static assert(!is(RoleId == TenantId));
  static assert(!__traits(compiles, { SiteId site; PageId page; site = page; }));
  assert(SiteId.parse("000123").value == "000123");
  assert(!SiteId.init.isAssigned);
  assertThrown(SiteId.init.value());
  assertThrown(SiteId.parse(""));
}
