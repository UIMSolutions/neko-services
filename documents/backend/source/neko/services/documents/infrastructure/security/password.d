/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// PBKDF2-HMAC-SHA256 password hashing (RFC 8018).
///
/// Encoded format: `pbkdf2-sha256$<iterations>$<salt b64url>$<hash b64url>`
module neko.services.documents.infrastructure.security.password;

import std.array : split;
import std.conv : to;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import neko.services.documents.ports.gateways;
import neko.services.documents.infrastructure.security.crypto;

@safe:

ubyte[32] pbkdf2Sha256(const(ubyte)[] password, const(ubyte)[] salt, uint iterations) {
  // single block (dkLen = 32 = hLen): T1 = U1 ^ U2 ^ … ^ Uc
  auto mac = HMAC!SHA256(password);
  mac.put(salt);
  mac.put(cast(const(ubyte)[])[0, 0, 0, 1]);
  ubyte[32] u = mac.finish();
  ubyte[32] t = u;
  foreach (_; 1 .. iterations) {
    mac.put(u[]);
    u = mac.finish();
    t[] ^= u[];
  }
  return t;
}

class Pbkdf2PasswordHasher : IPasswordHasher {
  enum prefix = "pbkdf2-sha256";
  private uint iterations;

  this(uint iterations = 210_000) {
    this.iterations = iterations;
  }

  string hash(string password) {
    auto salt = secureRandomBytes(16);
    auto dk = pbkdf2Sha256(cast(const(ubyte)[]) password, salt, iterations);
    return prefix ~ "$" ~ iterations.to!string ~ "$" ~ base64Url(salt) ~ "$" ~ base64Url(dk[]);
  }

  bool verify(string password, string encodedHash) {
    auto parts = encodedHash.split("$");
    if (parts.length != 4 || parts[0] != prefix)
      return false;
    try {
      auto rounds = parts[1].to!uint;
      if (rounds == 0 || rounds > 10_000_000)
        return false;
      auto dk = pbkdf2Sha256(cast(const(ubyte)[]) password, fromBase64Url(parts[2]), rounds);
      return constantTimeEquals(base64Url(dk[]), parts[3]);
    } catch (Exception) {
      return false;
    }
  }

  bool needsRehash(string encodedHash) {
    auto parts = encodedHash.split("$");
    try
      return parts.length != 4 || parts[0] != prefix || parts[1].to!uint < iterations;
    catch (Exception)
      return true;
  }
}

///
unittest {
  import std.digest : toHexString, LetterCase;

  // RFC 7914 §11 PBKDF2-HMAC-SHA256 test vector (first 32 bytes)
  auto dk = pbkdf2Sha256(cast(const(ubyte)[]) "passwd", cast(const(ubyte)[]) "salt", 1);
  assert(toHexString!(LetterCase.lower)(dk) == "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc");

  auto hasher = new Pbkdf2PasswordHasher(1000);
  auto h = hasher.hash("s3cret-pass");
  assert(hasher.verify("s3cret-pass", h));
  assert(!hasher.verify("wrong", h));
  assert(!hasher.verify("s3cret-pass", "garbage"));
  assert(!hasher.needsRehash(h));
  assert(new Pbkdf2PasswordHasher(2000).needsRehash(h));
  assert(h != hasher.hash("s3cret-pass")); // random salt
}
