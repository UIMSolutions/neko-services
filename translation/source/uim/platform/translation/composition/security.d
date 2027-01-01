/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The authentication mode of a configuration.
module uim.platform.translation.composition.security;

import uim.platform.translation.composition;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

SecuritySetup configureSecurity(TranslationConfig config) @trusted {
  auto s = new SecuritySetup;
  s.defaultTenant = config.defaultTenant;
  if (config.isDesktop) {
    import std.process : environment;

    s.mode = desktopMode;
    s.requireAuthentication = true;
    s.desktop = new DesktopSession(environment.get("USER", "user"));
    return s;
  }
  auto uaa = serviceCredentials(config.raw, "xsuaa");
  if (uaa.isObject && "verificationkey" in uaa) {
    s.verifier = new Rs256TokenVerifier(uaa["verificationkey"].get!string);
    s.requireAuthentication = true;
    s.mode = "xsuaa";
  } else if (config.authMode == "jwt") {
    auto secret = config.jwtSecret;
    if (secret.length == 0) {
      secret = randomToken(32);
      s.generatedSecret = true;
    }
    enforce(secret.length >= 32, "jwtSecret must have at least 32 characters");
    auto hs256 = new Hs256TokenVerifier(secret, 30);
    s.verifier = hs256;
    s.issuer = new Hs256TokenIssuer(hs256, config.tokenTtlSeconds, config.serviceName);
    s.requireAuthentication = true;
    s.mode = "jwt";
  }
  return s;
}
