/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Cryptographic primitives (Phobos only): base64url, SHA-256, HMAC-SHA256,
/// constant-time comparison and secure random bytes.
module neko.services.documents.infrastructure.security.crypto;

import std.base64 : Base64URLNoPadding;
import std.digest : toHexString, LetterCase;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256, sha256Of;
import neko.services.documents.ports.gateways;

@safe:

string base64Url(const(ubyte)[] data) pure {
  return Base64URLNoPadding.encode(data).idup;
}

ubyte[] fromBase64Url(string text) pure {
  import std.string : stripRight;

  return Base64URLNoPadding.decode(text.stripRight("="));
}

ubyte[32] hmacSha256(const(ubyte)[] key, const(ubyte)[] data) {
  auto mac = HMAC!SHA256(key);
  mac.put(data);
  return mac.finish();
}

/// Comparison whose duration does not depend on where the inputs differ.
bool constantTimeEquals(scope const(char)[] a, scope const(char)[] b) pure nothrow @nogc {
  if (a.length != b.length)
    return false;
  ubyte diff;
  foreach (i; 0 .. a.length)
    diff |= cast(ubyte)(a[i] ^ b[i]);
  return diff == 0;
}

/// Bytes from the operating system CSPRNG (/dev/urandom).
ubyte[] secureRandomBytes(size_t n) @trusted {
  import std.stdio : File;

  auto buffer = new ubyte[n];
  auto f = File("/dev/urandom", "rb");
  scope (exit)
    f.close();
  auto got = f.rawRead(buffer);
  if (got.length != n)
    throw new Exception("Cannot read from /dev/urandom");
  return buffer;
}

string sha256Hex(const(ubyte)[] data) {
  return toHexString!(LetterCase.lower)(sha256Of(data)).idup;
}

class SecureSecretGenerator : ISecretGenerator {
  string randomToken(size_t bytes = 32) {
    return base64Url(secureRandomBytes(bytes));
  }

  string sha256Hex(string value) {
    return .sha256Hex(cast(const(ubyte)[]) value);
  }
}

///
unittest {
  assert(base64Url(cast(const(ubyte)[]) "hi?") == "aGk_");
  assert(cast(const(char)[]) fromBase64Url("aGk_") == "hi?");
  assert(constantTimeEquals("abc", "abc") && !constantTimeEquals("abc", "abd") && !constantTimeEquals("a", "ab"));
  // RFC 4231 test case 2
  auto mac = hmacSha256(cast(const(ubyte)[]) "Jefe", cast(const(ubyte)[]) "what do ya want for nothing?");
  assert(toHexString!(LetterCase.lower)(mac) == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");
  auto gen = new SecureSecretGenerator;
  assert(gen.randomToken(32).length == 43 && gen.randomToken() != gen.randomToken());
  assert(gen.sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
}
