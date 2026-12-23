/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Minimal HS256 JSON Web Tokens for the REST API (Authorization: Bearer <token>).
module uim.platform.portal.infrastructure.security.jwt;

import std.base64 : Base64URLNoPadding;
import std.digest.hmac : hmac;
import std.digest.sha : SHA256;
import std.string : split;
import vibe.data.json : Json, parseJsonString;
import uim.platform.portal.infrastructure.security.random;

@safe:

struct TokenClaims {
  string subject;
  long issuedAt;
  long expiresAt;
}

class JwtService {
  private immutable(ubyte)[] secret;
  private long ttlSeconds;

  this(string secret, long ttlSeconds) {
    this.secret = (cast(immutable(ubyte)[]) secret).idup;
    this.ttlSeconds = ttlSeconds;
  }

  long ttl() const {
    return ttlSeconds;
  }

  string issue(string subject, long now = unixNow()) {
    auto header = b64(`{"alg":"HS256","typ":"JWT"}`);
    auto payload = Json.emptyObject;
    payload["sub"] = subject;
    payload["iat"] = now;
    payload["exp"] = now + ttlSeconds;
    auto body_ = header ~ "." ~ b64(payload.toString);
    return body_ ~ "." ~ sign(body_);
  }

  /// False if the token is malformed, forged or expired.
  bool verify(string token, out TokenClaims claims, long now = unixNow()) {
    auto parts = token.split(".");
    if (parts.length != 3)
      return false;
    try {
      auto header = parseJsonString(decodeText(parts[0]));
      if (header["alg"].opt!string != "HS256")
        return false;
      auto expected = cast(const(ubyte)[]) sign(parts[0] ~ "." ~ parts[1]);
      if (!constantTimeEquals(expected, cast(const(ubyte)[]) parts[2]))
        return false;
      auto payload = parseJsonString(decodeText(parts[1]));
      claims.subject = payload["sub"].opt!string;
      claims.issuedAt = payload["iat"].opt!long;
      claims.expiresAt = payload["exp"].opt!long;
      return claims.subject.length > 0 && claims.expiresAt > now;
    }
    catch (Exception)
      return false;
  }

  private string sign(string data) {
    auto mac = (cast(const(ubyte)[]) data).hmac!SHA256(secret);
    return Base64URLNoPadding.encode(mac[]).idup;
  }
}

private string decodeText(string part) @trusted {
  import std.utf : validate;

  auto s = cast(string) Base64URLNoPadding.decode(part);
  validate(s);
  return s;
}

private string b64(string s) {
  return Base64URLNoPadding.encode(cast(const(ubyte)[]) s).idup;
}

long unixNow() @trusted {
  import std.datetime.systime : Clock;

  return Clock.currTime.toUnixTime;
}

///
unittest {
  auto jwt = new JwtService("k", 60);
  auto t = jwt.issue("user-1", 1000);
  TokenClaims c;
  assert(jwt.verify(t, c, 1010) && c.subject == "user-1" && c.expiresAt == 1060);
  assert(!jwt.verify(t, c, 2000)); // expired
  assert(!jwt.verify(t ~ "x", c, 1010)); // forged signature
  assert(!new JwtService("other", 60).verify(t, c, 1010));
  assert(!jwt.verify("a.b", c, 1010));
}
