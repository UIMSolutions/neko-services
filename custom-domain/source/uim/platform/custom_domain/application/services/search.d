/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The central search of the header (ISearch): domains, certificates, keys,
/// TLS configurations, mappings, trusted certificates, DNS records and — for
/// administrators — users, roles and (in the provider tenant) tenants. Case
/// insensitive; exact and prefix matches of names rank first. PEM texts and
/// password hashes are never searched.
module uim.platform.custom_domain.application.services.search;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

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
  protected CustomDomainRepositories repos;
  protected CustomDomainPolicy policy;

  this(CustomDomainRepositories repos, CustomDomainPolicy policy) {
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

    string[string] domains;
    foreach (e; repos.domains.findAll(t)) {
      domains[e.id.value] = e.domainName;
      hit("domain", e.id.value, e.domainName, joined(e.environment, e.organizationId), matchScore(term, e.domainName,
          e.id.value, e.organizationId, e.spaceId));
    }
    foreach (e; repos.certificates.findAll(t))
      hit("certificate", e.id.value, e.name, joined(e.subjectDn, e.activatedDomains.join(", ")), matchScore(term, e.name,
          e.id.value, e.subjectDn, e.issuerDn, e.serialNumber, e.fingerprint, e.activatedDomains.join(" ")));
    foreach (e; repos.keys.findAll(t))
      hit("key", e.id.value, e.subject, e.domains.join(", "), matchScore(term, e.subject, e.id.value, e.domains.join(" ")));
    foreach (e; repos.tlsConfigurations.findAll(t))
      hit("tls", e.id.value, e.name, e.description, matchScore(term, e.name, e.id.value, e.description));
    foreach (e; repos.mappings.findAll(t))
      hit("mapping", e.id.value, e.customRoute, joined(e.standardRoute, e.applicationName), matchScore(term, e.customRoute,
          e.id.value, e.standardRoute, e.applicationName) * 9 / 10);
    foreach (e; repos.trustedCertificates.findAll(t))
      hit("trusted", e.id.value, e.subjectDn, domains.get(e.customDomainId.value, ""), matchScore(term, e.subjectDn,
          e.id.value, e.issuerDn, e.fingerprint) * 9 / 10);
    foreach (e; repos.dnsRecords.findAll(t))
      hit("dns", e.id.value, e.hostname, e.value, matchScore(term, e.hostname, e.id.value, e.value) * 8 / 10);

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
