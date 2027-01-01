/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Pure validation rules shared by the entities.
module uim.platform.custom_domain.domain.services.validation;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// "" or a plausible e-mail address (one @, a dot in the domain, no spaces).
void requireEmail(string email) {
  auto e = email.strip;
  auto at = e.indexOf('@');
  if (e.length && (at <= 0 || at != e.lastIndexOf('@') || !e[at + 1 .. $].canFind('.') || e.canFind(' ')
      || e[$ - 1] == '.' || e.length > 254))
    throw CustomDomainException.invalid("error.invalidEmail", email);
}

/// Throw invalid if a required text is empty (field: catalog key, e.g. "name").
void requireText(string value, string field) {
  if (value.strip.length == 0)
    throw CustomDomainException.invalid("error.required", "@field." ~ field);
}

/// Throw invalid if a text is longer than max characters.
void requireMaxLength(string value, size_t max, string field) {
  if (value.length > max)
    throw CustomDomainException.invalid("error.tooLong", "@field." ~ field, max.to!string);
}

/// Throw invalid if a number is outside [min, max].
void requireRange(long value, long min, long max, string field) {
  if (value < min || value > max)
    throw CustomDomainException.invalid("error.range", "@field." ~ field, min.to!string, max.to!string);
}

/// A fully qualified domain name (RFC 1035 labels, at least one dot); the
/// first label may be the wildcard "*". Internationalized names: punycode.
bool isDomainName(string name) pure {
  import std.ascii : isAlphaNum, isDigit;

  if (name.length == 0 || name.length > 253 || !name.canFind('.'))
    return false;
  size_t i;
  string last;
  foreach (label; name.splitter('.')) {
    if (!(i++ == 0 && label == "*")) {
      if (label.length == 0 || label.length > 63 || label[0] == '-' || label[$ - 1] == '-')
        return false;
      foreach (char c; label)
        if (!isAlphaNum(c) && c != '-')
          return false;
    }
    last = label;
  }
  foreach (char c; last) // "10.0.0.1" is an address
    if (!isDigit(c))
      return last != "*";
  return false;
}

void requireDomainName(string name) {
  requireText(name, "domainName");
  if (!isDomainName(name))
    throw CustomDomainException.invalid("error.domainName", name);
}

/// A route: a domain name with an optional path.
void requireRoute(string route, string field) {
  requireText(route, field);
  auto slash = route.indexOf('/');
  auto host = slash < 0 ? route : route[0 .. slash];
  if (!isDomainName(host) || route.length > 2000 || route.canFind(' '))
    throw CustomDomainException.invalid("error.route", "@field." ~ field, route);
}

/// Does the host belong to the domain: equal, a sub domain, or matched by its wildcard?
bool belongsToDomain(string host, string domainName) pure {
  auto d = domainName.startsWith("*.") ? domainName[2 .. $] : domainName;
  return host == d || host.endsWith("." ~ d);
}

bool isIpv4(string text) pure {
  auto parts = text.split(".");
  if (parts.length != 4)
    return false;
  foreach (p; parts) {
    if (p.length == 0 || p.length > 3 || !p.all!(c => c >= '0' && c <= '9') || p.to!int > 255)
      return false;
  }
  return true;
}

///
unittest {
  assert(isDomainName("shop.example.com") && isDomainName("*.example.com") && isDomainName("xn--mnchen-3ya.de"));
  assert(!isDomainName("localhost") && !isDomainName("a..b") && !isDomainName("-a.b") && !isDomainName("a b.c"));
  assert(!isDomainName("10.0.0.1") && !isDomainName("a.*.com") && !isDomainName("x.*"));
  assert(belongsToDomain("www.example.com", "example.com") && belongsToDomain("a.example.com", "*.example.com"));
  assert(!belongsToDomain("evilexample.com", "example.com"));
  assert(isIpv4("192.0.2.1") && !isIpv4("192.0.2.256") && !isIpv4("1.2.3"));
  requireRoute("shop.example.com/api", "customRoute");
  assert(failsWith(CustomDomainErrorKind.invalid, () { requireRoute("https://x.y", "customRoute"); }));
}
