/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A portal site: the launchpad end users open.
module uim.platform.portal.domain.entities.site;

import uim.platform.portal.domain.types;
import uim.platform.portal.domain.enumerations;

@safe:

struct Site {
  SiteId id;
  string name;
  /// URL slug, unique ("/s/<slug>").
  string slug;
  string description;
  SiteStatus status = SiteStatus.draft;
  string defaultLocale = "en";
  int publishedVersion;
  long createdAt;
  long updatedAt;
  string createdBy;

  bool isPublished() const pure nothrow {
    return status == SiteStatus.published;
  }
}
