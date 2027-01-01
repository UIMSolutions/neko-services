/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Compares the values of DNS records with the answers of a DNS server.
module uim.platform.custom_domain.domain.services.dns;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// The same text for the same value: host names in lower case without the final dot, addresses in their
/// short form, texts without quotation marks. MX: "10 mail.example.com".
string normalDnsValue(DnsRecordType type, string value) {
  auto v = value.strip;
  final switch (type) {
  case DnsRecordType.aRecord:
    return v;
  case DnsRecordType.aaaaRecord:
    import std.socket : Internet6Address, SocketException;

    try
      return (() @trusted => new Internet6Address(Internet6Address.parse(v), 0).toAddrString)();
    catch (SocketException)
      return v.toLower;
  case DnsRecordType.txtRecord:
    return v.length > 1 && v[0] == '"' && v[$ - 1] == '"' ? v[1 .. $ - 1] : v;
  case DnsRecordType.cnameRecord, DnsRecordType.mxRecord:
    return v.toLower.chomp(".").split.join(" ");
  }
}

/// Is the expected value among the answers? An MX record may be expected without its preference.
bool dnsAnswersMatch(DnsRecordType type, string expected, const string[] answers) {
  auto wanted = normalDnsValue(type, expected);
  foreach (a; answers) {
    auto found = normalDnsValue(type, a);
    if (found == wanted || (type == DnsRecordType.mxRecord && !wanted.canFind(' ') && found.endsWith(" " ~ wanted)))
      return true;
  }
  return false;
}

///
unittest {
  alias R = DnsRecordType;
  assert(dnsAnswersMatch(R.cnameRecord, "App.example.net", ["app.example.net."]));
  assert(!dnsAnswersMatch(R.cnameRecord, "app.example.net", ["other.example.net"]) && !dnsAnswersMatch(R.aRecord, "192.0.2.1", []));
  assert(dnsAnswersMatch(R.aaaaRecord, "2001:DB8:0:0::1", ["2001:db8::1"]));
  assert(dnsAnswersMatch(R.txtRecord, `"v=1 Abc"`, ["x", "v=1 Abc"]) && !dnsAnswersMatch(R.txtRecord, "v=1 abc", ["v=1 Abc"]));
  assert(dnsAnswersMatch(R.mxRecord, "mail.example.com", ["10 mail.example.com."]) && !dnsAnswersMatch(R.mxRecord,
      "20 mail.example.com", ["10 mail.example.com"]));
}
