/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.services.content_resolver;
// import neko.services.portal.domain.entities.site;
// import neko.services.portal.domain.entities.page;
// import neko.services.portal.domain.entities.section;
// import neko.services.portal.domain.entities.tile;
// import neko.services.portal.domain.entities.menu_item;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Resolved site tree — a fully expanded view of a site for rendering.
struct ResolvedSite {
  Site site;
  ResolvedPage[] pages;
  MenuItem[] menuItems;
}

struct ResolvedPage {
  Page page;
  ResolvedSection[] sections;
}

struct ResolvedSection {
  PortalSection section;
  Tile[] tiles;
}
