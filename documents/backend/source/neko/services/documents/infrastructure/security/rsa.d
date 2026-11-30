/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// RS256 (RSASSA-PKCS1-v1_5 + SHA-256) verification of tokens issued by
/// SAP XSUAA and forwarded by the approuter.
///
/// The public key is the `verificationkey` of the bound XSUAA instance
/// (PEM "PUBLIC KEY" / SubjectPublicKeyInfo or "RSA PUBLIC KEY" / PKCS#1).
module neko.services.documents.infrastructure.security.rsa;

import std.algorithm : canFind, startsWith;
import std.array : appender, split;
import std.base64 : Base64;
import std.bigint : BigInt, powmod;
import std.digest.sha : sha256Of;
import std.format : format;
import std.string : lineSplitter, strip;
import vibe.data.json;
import neko.services.documents.ports.gateways;
import neko.services.documents.infrastructure.security.crypto;
import neko.services.documents.infrastructure.security.jwt : audienceMatches, claimsOf, validateTimes;

@safe:

struct RsaPublicKey {
  BigInt modulus;
  BigInt exponent;
  size_t byteLength;
}

/// Parse a PEM encoded RSA public key.
RsaPublicKey parseRsaPublicKey(string pem) {
  auto body = appender!string;
  bool pkcs1 = pem.canFind("BEGIN RSA PUBLIC KEY");
  foreach (line; pem.lineSplitter) {
    auto l = line.strip;
    if (l.length == 0 || l.startsWith("-----"))
      continue;
    body ~= l;
  }
  const(ubyte)[] der = Base64.decode(body.data);

  if (!pkcs1) {
    // SubjectPublicKeyInfo ::= SEQUENCE { AlgorithmIdentifier, BIT STRING }
    auto spki = readTlv(der, 0x30);
    cast(void) readTlv(spki, 0x30); // algorithm identifier
    auto bits = readTlv(spki, 0x03);
    if (bits.length == 0 || bits[0] != 0)
      throw new Exception("unsupported BIT STRING padding");
    der = bits[1 .. $];
  }
  // RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }
  auto seq = readTlv(der, 0x30);
  auto n = readTlv(seq, 0x02);
  auto e = readTlv(seq, 0x02);
  while (n.length > 0 && n[0] == 0)
    n = n[1 .. $];

  RsaPublicKey key;
  key.modulus = toBigInt(n);
  key.exponent = toBigInt(e);
  key.byteLength = n.length;
  return key;
}

/// Verify an RSASSA-PKCS1-v1_5 SHA-256 signature.
bool verifyRs256(const ref RsaPublicKey key, const(ubyte)[] message, const(ubyte)[] signature) @trusted {
  if (signature.length != key.byteLength)
    return false;
  auto s = toBigInt(signature);
  if (s >= key.modulus)
    return false;
  auto m = powmod(s, cast() key.exponent, cast() key.modulus);
  auto em = toBytes(m, key.byteLength);

  // EM = 0x00 0x01 PS(0xff…) 0x00 DigestInfo(SHA-256) H
  static immutable ubyte[] digestInfo = [
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05,
    0x00, 0x04, 0x20
  ];
  auto hash = sha256Of(message);
  auto tLen = digestInfo.length + hash.length;
  if (key.byteLength < tLen + 11)
    return false;
  ubyte[] expected = new ubyte[key.byteLength];
  expected[0] = 0x00;
  expected[1] = 0x01;
  expected[2 .. $ - tLen - 1] = 0xff;
  expected[$ - tLen - 1] = 0x00;
  expected[$ - tLen .. $ - hash.length] = digestInfo[];
  expected[$ - hash.length .. $] = hash[];

  ubyte diff;
  foreach (i; 0 .. em.length)
    diff |= em[i] ^ expected[i];
  return diff == 0;
}

/// Verifies XSUAA access tokens (RS256). Cannot issue tokens.
class XsuaaTokenVerifier : ITokenService {
  private RsaPublicKey key;
  private string xsappname;
  private string clientId;

  this(string verificationKeyPem, string xsappname, string clientId) {
    this.key = parseRsaPublicKey(verificationKeyPem);
    this.xsappname = xsappname;
    this.clientId = clientId;
  }

  string issue(const ref TokenClaims claims) {
    throw new Exception("XSUAA tokens are issued by XSUAA, not by this service");
  }

  bool verify(string token, long now, out TokenClaims c, out string error) {
    auto parts = token.strip.split(".");
    if (parts.length != 3) {
      error = "malformed token";
      return false;
    }
    try {
      auto header = parseJsonString(cast(string) fromBase64Url(parts[0]).idup);
      if (header["alg"].opt!string("") != "RS256") {
        error = "unsupported algorithm";
        return false;
      }
      if (!verifyRs256(key, cast(const(ubyte)[])(parts[0] ~ "." ~ parts[1]), fromBase64Url(parts[2]))) {
        error = "invalid signature";
        return false;
      }
      auto p = parseJsonString(cast(string) fromBase64Url(parts[1]).idup);
      if (!validateTimes(p, now, error))
        return false;
      c = claimsOf(p);
      c.origin = "xsuaa";
      // the token must be meant for this application
      bool forUs = (clientId.length > 0 && audienceMatches(p["aud"], clientId))
        || (xsappname.length > 0 && (audienceMatches(p["aud"], xsappname)
            || c.scopes.canFind!(s => s.startsWith(xsappname ~ "."))));
      if (!forUs && (clientId.length > 0 || xsappname.length > 0)) {
        error = "token was not issued for this application";
        return false;
      }
      return true;
    } catch (Exception e) {
      error = "malformed token";
      return false;
    }
  }
}

// ── DER / BigInt helpers ────────────────────────────────────────────────────

private const(ubyte)[] readTlv(ref const(ubyte)[] input, ubyte expectedTag) {
  if (input.length < 2 || input[0] != expectedTag)
    throw new Exception(format("DER: expected tag 0x%02x", expectedTag));
  size_t pos = 1;
  size_t length = input[pos++];
  if (length & 0x80) {
    auto count = length & 0x7f;
    if (count == 0 || count > 4 || pos + count > input.length)
      throw new Exception("DER: bad length");
    length = 0;
    foreach (_; 0 .. count)
      length = (length << 8) | input[pos++];
  }
  if (pos + length > input.length)
    throw new Exception("DER: truncated");
  auto value = input[pos .. pos + length];
  input = input[pos + length .. $];
  return value;
}

private BigInt toBigInt(const(ubyte)[] bytes) {
  auto hex = appender!string;
  hex ~= "0x0";
  foreach (b; bytes)
    hex ~= format("%02x", b);
  return BigInt(hex.data);
}

private ubyte[] toBytes(BigInt value, size_t length) @trusted {
  import std.array : replace;

  // BigInt formats hex in groups separated by '_'
  auto hex = format("%x", value).replace("_", "");
  if (hex.length % 2)
    hex = "0" ~ hex;
  auto raw = new ubyte[hex.length / 2];
  foreach (i; 0 .. raw.length) {
    import std.conv : to;

    raw[i] = hex[2 * i .. 2 * i + 2].to!ubyte(16);
  }
  if (raw.length >= length)
    return raw[$ - length .. $];
  auto padded = new ubyte[length];
  padded[length - raw.length .. $] = raw[];
  return padded;
}

///
unittest {
  // key pair and token generated with openssl for this test
  enum pem = `-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAu0Ay3dcHZ2p0tfL0t/X9
GHHuB516bUOA3PHZW4glF4wgAQWRBR+y/m8t0JWfcy87Gtqb9O43iKmP4yrLTl+7
aUToN42P1RyI2wBx+KOBCfiJwim6PbXoCFMd6PvIaW646Bbg06nIU2uK/EoMGDsS
VlypABt/dJswjVc2OeFB9w+NYSVs1/O1eUWn3SaYjSOwYKLL61fU13hRP01UXVvZ
QcyNoFFEYiSP7k7BFARoxZE6cgjfWp3/amJfx1lCafcves0NwRsYJRQ1AWcwZJC9
+R4mNLOUKHDwuNvxH2/IauF3UKkdgzNFhMErT+bRPjVB+pksMTyZD1lIwS4/H+V5
6QIDAQAB
-----END PUBLIC KEY-----`;
  enum token = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1LTEiLCJ1c2VyX25hbWUiOiJqYW5lIiwiemlkIjoidGVuYW50LXgiLCJzY29wZSI6WyJ1aW0tbG9nZ2luZyF0MS5SZWFkIiwib3BlbmlkIl0sImV4cCI6NDEwMjQ0NDgwMCwiaWF0IjoxNzAwMDAwMDAwLCJhdWQiOlsidWltLWxvZ2dpbmchdDEiXSwiaXNzIjoiaHR0cHM6Ly94LmF1dGhlbnRpY2F0aW9uLmV1MTAuaGFuYS5vbmRlbWFuZC5jb20vb2F1dGgvdG9rZW4ifQ.IJ2D_iBtd6r7Jx1R6q1TcQ41_ppV3hZccI480E0wscxU8DAU-wpTumIkgOdAomQJ3Erjw1ry3yYf2_bCZ87pwdQY3VNaXTc9INBofNJdXt3uW7GM9NBGGsn1Y4DvCBVJLhnNMFBPWn2oXOgJQlgnVKy6CZu827YM1zai99WLx5tRLrpwPzKs2U8yanIWCdNePDs9hDCxhYDltWFeUYUyGTx1okt0M96-6JK7V_mVsiwKwRL6PeOD2prJ0NYsMGCEQmgW2xv7JeQJuWeLZOGpMg-Kq8ZM9nCazk5IGMnc0ZWUZRlh9VXrTcLAFwf8hifiphf_ic7gK_NT6pWPLHpDrA";

  auto verifier = new XsuaaTokenVerifier(pem, "uim-logging!t1", "");
  TokenClaims c;
  string error;
  assert(verifier.verify(token, 1_800_000_000, c, error), error);
  assert(c.origin == "xsuaa" && c.userName == "jane" && c.tenantId == "tenant-x" && c.subject == "u-1");
  assert(c.scopes == ["uim-logging!t1.Read", "openid"]);

  // tampered payload
  auto parts = token.split(".");
  auto forged = parts[0] ~ "." ~ base64Url(cast(const(ubyte)[]) `{"sub":"x","exp":4102444800}`) ~ "." ~ parts[2];
  assert(!verifier.verify(forged, 1_800_000_000, c, error) && error == "invalid signature");
  // other application
  assert(!new XsuaaTokenVerifier(pem, "other-app", "").verify(token, 1_800_000_000, c, error));
  // expired
  assert(!verifier.verify(token, 4_102_444_800 + 60, c, error) && error == "token expired");
}
