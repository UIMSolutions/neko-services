/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The central search of the header (ISearch): projects, texts with their
/// translations, the glossary, jobs and — for administrators — users, roles
/// and (in the provider tenant) tenants. Case insensitive; exact and prefix
/// matches of names rank first. Password hashes are never searched.
module uim.platform.translation.application.services.search;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// How well a term matches: 100 exact name, 80 name prefix, 60 in the name,
/// 40 in the id, 20 in the other texts, 0 no match.
int matchScore(string term, string name, string id, const string[] others...) {
  auto n = name.toLower;
  if (n == term)
    return 100;
  if (n.startsWith(term))
    return 80;
  if (n.canFind(term))
    return 60;
  if (id.toLower.canFind(term))
    return 40;
  foreach (o; others)
    if (o.toLower.canFind(term))
      return 20;
  return 0;
}

/// Non-empty parts separated by " · ".
private string joined(const string[] parts...) {
  return parts.filter!(p => p.length > 0).join(" · ");
}

class SearchService : ISearch {
  protected TranslationRepositories repos;
  protected TranslationPolicy policy;

  this(TranslationRepositories repos, TranslationPolicy policy) {
    this.repos = repos;
    this.policy = policy;
  }

  SearchHit[] search(TenantId t, string text, size_t top, const Caller caller) {
    caller.require(readScope);
    auto term = text.strip.toLower;
    if (term.length == 0)
      return null;
    SearchHit[] hits;
    void hit(string type, string id, string title, string description, int score) {
      if (score > 0)
        hits ~= SearchHit(type, id, title, description, score);
    }

    string[string] projects;
    foreach (e; repos.projects.findAll(t)) {
      projects[e.id.value] = e.name;
      hit("project", e.id.value, e.name, joined(e.description, e.targetLanguages.join(", ")), matchScore(term, e.name, e.id.value,
          e.description, e.repositoryUrl, e.abapSystemId));
    }
    foreach (e; repos.texts.findAll(t))
      hit("text", e.id.value, e.name, joined(projects.get(e.projectId.value, ""), e.sourceText), max(matchScore(term, e.sourceText,
          e.id.value, e.translations.map!(x => x.text).join(" ")), matchScore(term, e.name, "")) * 9 / 10);
    foreach (e; repos.glossary.findAll(t))
      hit("glossary", e.id.value, e.name, joined(e.targetTerm, e.context), max(matchScore(term, e.sourceTerm, e.id.value, e.context),
          matchScore(term, e.targetTerm, "")));
    foreach (e; repos.jobs.findAll(t))
      hit("job", e.id.value, e.name, joined(e.status, e.statusMessage), matchScore(term, e.name, e.id.value, e.content) * 8 / 10);
    if (caller.has(adminScope)) {
      foreach (u; repos.users.findAll(t))
        hit("user", u.id.value, u.displayName.length ? u.displayName : u.id.value, joined(u.id.value, u.email),
          max(matchScore(term, u.displayName, u.id.value, u.email), matchScore(term, u.id.value, u.id.value)));
      foreach (r; repos.roles.findAll(t))
        hit("role", r.id.value, r.name, r.description, matchScore(term, r.name, r.id.value, r.description));
      if (t.value == policy.providerTenant)
        foreach (e; repos.tenants.findAll(t))
          hit("tenant", e.id.value, e.name, joined(e.id.value, e.plan, e.status), max(matchScore(term, e.name, e.id.value,
              e.description, e.contactEmail), matchScore(term, e.id.value, e.id.value)));
    }
    hits.sort!((a, b) => a.score != b.score ? a.score > b.score : a.title < b.title);
    auto limit = min(top == 0 ? 20 : top, maxSearchHits);
    return hits.length > limit ? hits[0 .. limit] : hits;
  }
}

///
unittest {
  assert(matchScore("shop.de", "Shop.de", "x") == 100 && matchScore("shop", "Shop.de", "x") == 80);
  assert(matchScore("de", "Shop.de", "x") == 60 && matchScore("p1", "Z", "p1") == 40);
  assert(matchScore("demo", "x", "y", "a demo") == 20 && matchScore("zzz", "x", "y") == 0);
}
