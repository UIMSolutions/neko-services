/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// PBKDF2-HMAC-SHA256 password hashing (driven adapter for IPasswordHasher).
/// Format: `pbkdf2-sha256$<iterations>$<salt base64>$<hash base64>`.
module uim.platform.portal.infrastructure.security.password;

import std.algorithm : splitter;
import std.array : array;
import std.base64 : Base64;
import std.conv : to;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import std.format : format;
import uim.platform.portal.ports.services;
import uim.platform.portal.infrastructure.security.random;

@safe:

class Pbkdf2PasswordHasher : IPasswordHasher {
  private uint iterations;

  this(uint iterations = 210_000) {
    this.iterations = iterations;
  }

  string hash(string password) {
    auto salt = randomBytes(16);
    auto dk = pbkdf2Sha256(cast(const(ubyte)[]) password, salt, iterations, 32);
    return format("pbkdf2-sha256$%d$%s$%s", iterations, Base64.encode(salt), Base64.encode(dk));
  }

  bool verify(string password, string encoded) {
    try {
      auto parts = encoded.splitter('$').array;
      if (parts.length != 4 || parts[0] != "pbkdf2-sha256")
        return false;
      auto iter = parts[1].to!uint;
      if (iter == 0 || iter > 10_000_000)
        return false;
      auto salt = Base64.decode(parts[2]);
      auto expected = Base64.decode(parts[3]);
      auto dk = pbkdf2Sha256(cast(const(ubyte)[]) password, salt, iter, expected.length);
      return constantTimeEquals(dk, expected);
    }
    catch (Exception)
      return false;
  }
}

/// RFC 8018 PBKDF2 with HMAC-SHA256.
ubyte[] pbkdf2Sha256(const(ubyte)[] password, const(ubyte)[] salt, uint iterations, size_t dkLen) {
  ubyte[] result;
  for (uint block = 1; result.length < dkLen; block++) {
    ubyte[4] be = [cast(ubyte)(block >> 24), cast(ubyte)(block >> 16), cast(ubyte)(block >> 8), cast(ubyte) block];
    auto mac = HMAC!SHA256(password);
    mac.put(salt);
    mac.put(be[]);
    ubyte[32] u = mac.finish();
    ubyte[32] t = u;
    foreach (_; 1 .. iterations) {
      auto m = HMAC!SHA256(password);
      m.put(u[]);
      u = m.finish();
      t[] ^= u[];
    }
    result ~= t[];
  }
  return result[0 .. dkLen];
}

///
unittest {
  import std.digest : toHexString, LetterCase;

  // RFC 7914 §11 test vector (PBKDF2-HMAC-SHA256, P="passwd", S="salt", c=1)
  auto dk = pbkdf2Sha256(cast(const(ubyte)[]) "passwd", cast(const(ubyte)[]) "salt", 1, 16);
  assert(dk.toHexString!(LetterCase.lower) == "55ac046e56e3089fec1691c22544b605");

  auto h = new Pbkdf2PasswordHasher(1000);
  auto enc = h.hash("secret12345");
  assert(h.verify("secret12345", enc));
  assert(!h.verify("secret12346", enc));
  assert(!h.verify("x", "garbage"));
}
