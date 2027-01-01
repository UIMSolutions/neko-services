/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Distinguished names, and which host names a certificate covers.
module uim.platform.custom_domain.domain.services.names;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// One attribute of a distinguished name: type "CN", value "shop.example.com".
alias NameAttribute = Tuple!(string, "type", string, "value");

/// "CN=shop.example.com, O=Example\, Inc." → its attributes in order; a comma in a value is written "\,".
/// Throws invalid for other attribute types, empty values and anything that is not a name.
NameAttribute[] parseSubject(string subject) {
  CustomDomainException bad() {
    return CustomDomainException.invalid("error.importValue", "@field.subject", subject);
  }

  string[] parts = [""];
  bool escaped;
  foreach (char c; subject) {
    if (c < 0x20 || c == 0x7f)
      throw bad();
    if (!escaped && c == '\\')
      escaped = true;
    else if (!escaped && c == ',')
      parts ~= "";
    else {
      parts[$ - 1] ~= c;
      escaped = false;
    }
  }
  NameAttribute[] attributes;
  foreach (part; parts) {
    auto at = part.indexOf('=');
    if (escaped || at <= 0)
      throw bad();
    auto type = part[0 .. at].strip, value = part[at + 1 .. $].strip;
    auto known = ["CN", "O", "OU", "L", "ST", "C", "DC", "emailAddress"].find!(k => k.toLower == type.toLower);
    if (known.empty || value.length == 0 || (known.front == "C" && value.length != 2))
      throw bad();
    attributes ~= NameAttribute(known.front, value);
  }
  return attributes;
}

/// Does one of the names of a certificate (subject alternative names) serve the domain?
/// The domain itself, a wildcard one level above it, or, as applications of the domain example.com
/// have host names below it, the wildcard *.example.com.
bool coversDomain(const string[] names, string domain) {
  auto dot = domain.indexOf('.');
  auto parent = dot < 0 || domain.startsWith("*.") ? "" : "*" ~ domain[dot .. $];
  return names.map!(n => n.toLower).any!(n => n == domain || n == "*." ~ domain || (parent.length && n == parent));
}

///
unittest {
  auto n = parseSubject(`cn=shop.example.com, O=Example\, Inc., C=DE`);
  assert(n.length == 3 && n[0] == NameAttribute("CN", "shop.example.com") && n[1].value == "Example, Inc.");
  foreach (wrong; ["", "shop", "CN=", "XY=1", "CN=a,", "C=Germany", "CN=a\n", `CN=a\`])
    assert(failsWith(CustomDomainErrorKind.invalid, () { parseSubject(wrong); }), wrong);

  assert(coversDomain(["SHOP.example.com"], "shop.example.com") && coversDomain(["*.example.com"], "shop.example.com"));
  assert(coversDomain(["*.example.com"], "example.com") && coversDomain(["*.example.com"], "*.example.com"));
  assert(!coversDomain(["*.example.com"], "a.b.example.com") && !coversDomain(["example.com"], "*.example.com"));
  assert(!coversDomain(["shop.example.com"], "example.com") && !coversDomain([], "example.com"));
  assert(!coversDomain(["*.com"], "*.example.com"));
}
