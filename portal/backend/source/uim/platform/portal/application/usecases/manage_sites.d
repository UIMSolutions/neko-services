/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.application.usecases.manage_sites;

import std.algorithm : any, sort;
import std.string : strip, toLower;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application.dtos;

@safe:

class ManageSites : IManageSites {
  private ISiteRepository sites;

  this(ISiteRepository sites) {
    this.sites = sites;
  }

  Site[] list(in Principal who) {
    who.require(Right.sitesRead);
    auto result = sites.all;
    result.sort!((a, b) => a.name < b.name);
    return result;
  }

  Site get(in Principal who, SiteId id) {
    who.require(Right.sitesRead);
    return load(id);
  }

  Site create(in Principal who, SiteInput input) {
    who.require(Right.sitesWrite);
    Site s;
    s.id = SiteId(newId());
    s.createdAt = s.updatedAt = nowStdTime;
    s.createdBy = who.username;
    apply(s, input);
    sites.save(s);
    return s;
  }

  Site update(in Principal who, SiteId id, SiteInput input) {
    who.require(Right.sitesWrite);
    auto s = load(id);
    validate(s.status != SiteStatus.archived, "archived sites cannot be changed", "error.siteArchived");
    apply(s, input);
    s.updatedAt = nowStdTime;
    sites.save(s);
    return s;
  }

  Site publish(in Principal who, SiteId id) {
    who.require(Right.sitesPublish);
    auto s = load(id);
    validate(s.status != SiteStatus.archived, "archived sites cannot be published", "error.siteArchived");
    s.status = SiteStatus.published;
    s.publishedVersion++;
    s.updatedAt = nowStdTime;
    sites.save(s);
    return s;
  }

  Site unpublish(in Principal who, SiteId id) {
    who.require(Right.sitesPublish);
    auto s = load(id);
    validate(s.status == SiteStatus.published, "site is not published", "error.siteNotPublished");
    s.status = SiteStatus.draft;
    s.updatedAt = nowStdTime;
    sites.save(s);
    return s;
  }

  void remove(in Principal who, SiteId id) {
    who.require(Right.sitesDelete);
    load(id);
    sites.remove(id);
  }

  private Site load(SiteId id) {
    Site s;
    if (!sites.tryGet(id, s))
      throw new NotFoundException("site " ~ id.value ~ " not found");
    return s;
  }

  private void apply(ref Site s, SiteInput input) {
    s.name = input.name.strip;
    s.slug = input.slug.strip.toLower;
    s.description = input.description.strip;
    validate(s.name.length > 0 && s.name.length <= 120, "name is required (max. 120 characters)", "error.nameRequired");
    validate(isValidSlug(s.slug), "slug must be 2–64 lower-case letters, digits or '-'", "error.slug");
    Locale l;
    validate(tryParseLocale(input.defaultLocale, l), "unsupported language", "error.locale");
    s.defaultLocale = cast(string) l;
    auto id = s.id;
    auto slug = s.slug;
    if (sites.all.any!(o => o.slug == slug && o.id != id))
      throw new ConflictException("slug '" ~ slug ~ "' is already used", "error.slugTaken");
  }
}
