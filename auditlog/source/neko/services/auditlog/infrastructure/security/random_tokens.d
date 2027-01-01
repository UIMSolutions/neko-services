/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.security.random_tokens;

import std.base64 : Base64URLNoPadding;
import std.stdio : File;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

/// Random bytes of the operating system.
ubyte[] secureRandom(size_t length) @trusted {
  auto f = File("/dev/urandom", "rb");
  f.setvbuf(null, _IONBF);
  auto bytes = f.rawRead(new ubyte[length]);
  if (bytes.length != length)
    throw new AuditLogException("No random numbers available");
  return bytes;
}

private enum _IONBF = 2;

class RandomTokenGenerator : ITokenGenerator {
  string newToken() {
    return Base64URLNoPadding.encode(secureRandom(32)).idup;
  }
}
