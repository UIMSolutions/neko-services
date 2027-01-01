/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Protocol versions, cipher suites, HTTP/2 and HSTS of custom domains.
module uim.platform.custom_domain.domain.entities.tls_configuration;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct TlsConfiguration {
  mixin TenantEntity!TlsConfigurationId;

  string name;
  string description;
  TlsProtocolVersion minProtocolVersion = TlsProtocolVersion.tls1_2;
  TlsProtocolVersion maxProtocolVersion = TlsProtocolVersion.tls1_3;
  string[] cipherSuites; /// empty: the defaults of the platform
  bool http2Enabled = true;
  bool hstsEnabled;
  long hstsMaxAge = 31_536_000; /// seconds
  bool hstsIncludeSubDomains;

  /// TLS 1.0 and 1.1 are deprecated (RFC 8996).
  bool isWeak() const {
    return minProtocolVersion < TlsProtocolVersion.tls1_2;
  }

  void validate() const {
    requireId(id.value, "id");
    requireText(name, "name");
    requireMaxLength(name, 253, "name");
    requireMaxLength(description, 1000, "description");
    requireRange(hstsMaxAge, 0, 63_072_000, "hstsMaxAge");
    if (minProtocolVersion > maxProtocolVersion)
      throw CustomDomainException.invalid("error.protocolOrder");
  }
}

///
unittest {
  TlsConfiguration t;
  t.id = TlsConfigurationId("t");
  t.name = "modern";
  t.validate();
  assert(!t.isWeak);
  t.minProtocolVersion = TlsProtocolVersion.tls1_3;
  t.maxProtocolVersion = TlsProtocolVersion.tls1_2;
  assert(failsWith(CustomDomainErrorKind.invalid, () { t.validate(); }));
}
