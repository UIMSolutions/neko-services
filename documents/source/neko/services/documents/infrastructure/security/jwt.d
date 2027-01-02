/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// JSON Web Tokens signed with HMAC-SHA256 (HS256) for locally issued tokens.
///
/// Verification only accepts "HS256" (no "alg": "none" / algorithm confusion),
/// checks the signature in constant time and validates exp, nbf, iss and aud.
module neko.services.documents.infrastructure.security.jwt;

import std.algorithm : canFind, map;
import std.array : array, split;
import std.string : strip;
import vibe.data.json;
import neko.services.documents.ports.gateways;
import neko.services.documents.infrastructure.security.crypto;

@safe:

/// Allowed clock skew between issuer and verifier (seconds).
enum long clockSkewSeconds = 30;

class Hs256TokenService : ITokenService {
  private immutable(ubyte)[] key;
  private string issuer;
  private string audience;
  private string headerPart;

  this(string signingSecret, string issuer, string audience) {
    this.key = cast(immutable(ubyte)[]) signingSecret.idup;
    this.issuer = issuer;
    this.audience = audience;
    this.headerPart = base64Url(cast(const(ubyte)[]) `{"alg":"HS256","typ":"JWT"}`);
  }

  string issue(const ref TokenClaims c) {
    auto payload = Json.emptyObject;
    payload["iss"] = c.issuer;
    payload["sub"] = c.subject;
    payload["aud"] = c.audience;
    payload["zid"] = c.tenantId;
    payload["user_name"] = c.userName;
    payload["name"] = c.name;
    payload["email"] = c.email;
    payload["scope"] = Json(c.scopes.map!(s => Json(s)).array);
    payload["jti"] = c.tokenId;
    payload["iat"] = c.issuedAt;
    payload["nbf"] = c.issuedAt;
    payload["exp"] = c.expiresAt;
    auto signingInput = headerPart ~ "." ~ base64Url(cast(const(ubyte)[]) payload.toString);
    return signingInput ~ "." ~ sign(signingInput);
  }

  bool verify(string token, long now, out TokenClaims c, out string error) {
    auto parts = token.strip.split(".");
    if (parts.length != 3) {
      error = "malformed token";
      return false;
    }
    try {
      auto header = parseJsonString(cast(string) fromBase64Url(parts[0]).idup);
      if (header.type != Json.Type.object || header["alg"].opt!string("") != "HS256") {
        error = "unsupported algorithm";
        return false;
      }
      if (!constantTimeEquals(sign(parts[0] ~ "." ~ parts[1]), parts[2])) {
        error = "invalid signature";
        return false;
      }
      auto p = parseJsonString(cast(string) fromBase64Url(parts[1]).idup);
      if (!validateTimes(p, now, error))
        return false;
      if (p["iss"].opt!string("") != issuer) {
        error = "wrong issuer";
        return false;
      }
      if (!audienceMatches(p["aud"], audience)) {
        error = "wrong audience";
        return false;
      }
      c = claimsOf(p);
      c.origin = "local";
      return true;
    } catch (Exception e) {
      error = "malformed token";
      return false;
    }
  }

  private string sign(string signingInput) {
    return base64Url(hmacSha256(key, cast(const(ubyte)[]) signingInput)[]);
  }
}

// ── helpers shared with the RS256 verifier ──────────────────────────────────

bool validateTimes(Json payload, long now, out string error) {
  if (payload.type != Json.Type.object) {
    error = "malformed payload";
    return false;
  }
  auto exp = numberOf(payload["exp"]);
  if (exp <= 0 || exp + clockSkewSeconds <= now) {
    error = "token expired";
    return false;
  }
  auto nbf = numberOf(payload["nbf"]);
  if (nbf > 0 && nbf - clockSkewSeconds > now) {
    error = "token not yet valid";
    return false;
  }
  return true;
}

bool audienceMatches(Json aud, string expected) @trusted {
  if (expected.length == 0)
    return true;
  if (aud.type == Json.Type.string)
    return aud.get!string == expected;
  if (aud.type == Json.Type.array)
    foreach (a; aud)
      if (a.type == Json.Type.string && a.get!string == expected)
        return true;
  return false;
}

long numberOf(Json v) {
  if (v.type == Json.Type.int_)
    return v.get!long;
  if (v.type == Json.Type.float_)
    return cast(long) v.get!double;
  return 0;
}

string[] stringsOf(Json v) @trusted {
  string[] list;
  if (v.type == Json.Type.array)
    foreach (x; v)
      if (x.type == Json.Type.string)
        list ~= x.get!string;
  if (v.type == Json.Type.string)
    list = v.get!string.split(" ");
  return list;
}

TokenClaims claimsOf(Json p) {
  TokenClaims c;
  c.issuer = p["iss"].opt!string("");
  c.subject = p["sub"].opt!string(p["user_id"].opt!string(""));
  if (p["aud"].type == Json.Type.string)
    c.audience = p["aud"].get!string;
  c.tenantId = p["zid"].opt!string("");
  c.userName = p["user_name"].opt!string("");
  c.name = p["name"].opt!string("");
  if (c.name.length == 0) {
    auto given = p["given_name"].opt!string("");
    auto family = p["family_name"].opt!string("");
    c.name = (given ~ " " ~ family).strip;
  }
  c.email = p["email"].opt!string("");
  c.scopes = stringsOf(p["scope"]);
  c.tokenId = p["jti"].opt!string("");
  c.issuedAt = numberOf(p["iat"]);
  c.expiresAt = numberOf(p["exp"]);
  return c;
}

///
unittest {
  auto svc = new Hs256TokenService("0123456789abcdef0123456789abcdef", "iss-a", "aud-a");
  TokenClaims c;
  c.issuer = "iss-a";
  c.audience = "aud-a";
  c.subject = "u1";
  c.tenantId = "t1";
  c.userName = "jane";
  c.scopes = ["documents.Read", "documents.Write"];
  c.issuedAt = 1_000;
  c.expiresAt = 2_000;

  auto token = svc.issue(c);
  TokenClaims back;
  string error;
  assert(svc.verify(token, 1_500, back, error), error);
  assert(back.subject == "u1" && back.tenantId == "t1" && back.scopes == c.scopes && back.origin == "local");

  // expiry (with skew), tampering, other key, other issuer, alg=none
  assert(!svc.verify(token, 2_100, back, error) && error == "token expired");
  auto parts = token.split(".");
  assert(!svc.verify(parts[0] ~ "." ~ parts[1] ~ "." ~ parts[2][0 .. $ - 2] ~ "AA", 1_500, back, error));
  assert(!new Hs256TokenService("another-secret-another-secret-xx", "iss-a", "aud-a").verify(token, 1_500, back, error));
  assert(!new Hs256TokenService("0123456789abcdef0123456789abcdef", "iss-b", "aud-a").verify(token, 1_500, back, error));
  auto none = base64Url(cast(const(ubyte)[]) `{"alg":"none"}`) ~ "." ~ parts[1] ~ ".";
  assert(!svc.verify(none, 1_500, back, error) && error == "unsupported algorithm");
  assert(!svc.verify("abc", 1_500, back, error));
}
