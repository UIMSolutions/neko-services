/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Cryptographically secure random bytes and tokens.
module uim.platform.portal.infrastructure.security.random;

import std.base64 : Base64URLNoPadding;
import vibe.crypto.cryptorand : secureRNG;

@safe:

ubyte[] randomBytes(size_t n) @trusted {
  auto buf = new ubyte[n];
  secureRNG.read(buf);
  return buf;
}

/// URL-safe random token with `bytes` bytes of entropy.
string randomToken(size_t bytes = 32) @trusted {
  return Base64URLNoPadding.encode(randomBytes(bytes)).idup;
}

/// Constant-time comparison (no early exit on the first difference).
bool constantTimeEquals(const(ubyte)[] a, const(ubyte)[] b) pure nothrow @nogc {
  if (a.length != b.length)
    return false;
  ubyte diff;
  foreach (i; 0 .. a.length)
    diff |= a[i] ^ b[i];
  return diff == 0;
}

///
unittest {
  assert(randomBytes(16).length == 16);
  assert(randomToken() != randomToken());
  assert(constantTimeEquals([1, 2], [1, 2]) && !constantTimeEquals([1, 2], [1, 3]) && !constantTimeEquals([1], [1, 2]));
}
