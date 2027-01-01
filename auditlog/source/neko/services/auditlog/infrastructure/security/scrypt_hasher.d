/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.security.scrypt_hasher;

import std.base64 : Base64;
import std.string : representation;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

private extern (C) nothrow @nogc int EVP_PBE_scrypt(const char* pass, size_t passlen, const ubyte* salt, size_t saltlen,
    ulong n, ulong r, ulong p, ulong maxmem, ubyte* key, size_t keylen);

/// scrypt through OpenSSL. Format: scrypt$N$r$p$salt$key
class ScryptPasswordHasher : IPasswordHasher {
  private ulong n;
  private enum ulong r = 8, p = 3;

  /// The default is the OWASP setting for 32 MiB. Tests use a small n.
  this(ulong n = 1 << 15) {
    this.n = n;
  }

  string hash(string password) {
    auto salt = secureRandom(16);
    return "scrypt$%s$%s$%s$%s$%s".format(n, r, p, Base64.encode(salt), Base64.encode(derive(password, salt, n, r, p)));
  }

  bool verify(string password, string hash) {
    auto parts = hash.split("$");
    if (parts.length != 6 || parts[0] != "scrypt")
      return false;
    try {
      auto expected = Base64.decode(parts[5]);
      auto actual = derive(password, Base64.decode(parts[4]), parts[1].to!ulong, parts[2].to!ulong, parts[3].to!ulong);
      if (expected.length != actual.length)
        return false;
      uint difference;
      foreach (i; 0 .. actual.length) // constant time
        difference |= expected[i] ^ actual[i];
      return difference == 0;
    } catch (Exception)
      return false;
  }

  private static ubyte[] derive(string password, const ubyte[] salt, ulong n, ulong r, ulong p) @trusted {
    auto key = new ubyte[32];
    if (EVP_PBE_scrypt(password.ptr, password.length, salt.ptr, salt.length, n, r, p, 128 * 1024 * 1024,
        key.ptr, key.length) != 1)
      throw new AuditLogException("Password hashing failed");
    return key;
  }
}
///
unittest {
  auto hasher = new ScryptPasswordHasher(1024);
  auto h = hasher.hash("correct horse");
  assert(hasher.verify("correct horse", h));
  assert(!hasher.verify("wrong", h));
  assert(!hasher.verify("correct horse", "nonsense"));
  assert(h != hasher.hash("correct horse")); // salted
}
