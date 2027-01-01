/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.security.jwt_verifier;

import std.base64 : Base64URLNoPadding;
import std.string : representation;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

private extern (C) nothrow @nogc {
  void* BIO_new_mem_buf(const void*, int);
  int BIO_free(void*);
  void* PEM_read_bio_PUBKEY(void*, void**, void*, void*);
  void EVP_PKEY_free(void*);
  void* EVP_MD_CTX_new();
  void EVP_MD_CTX_free(void*);
  const(void)* EVP_sha256();
  int EVP_DigestVerifyInit(void*, void**, const void*, void*, void*);
  int EVP_DigestVerify(void*, const ubyte*, size_t, const ubyte*, size_t);
}

/// Checks RS256 tokens (XSUAA and most OIDC providers) against one public key.
class JwtVerifier : IBearerVerifier {
  private string publicKey;
  private string issuer;
  private string audience;

  /// `publicKey` is PEM. Empty `issuer` or `audience` are not checked.
  this(string publicKey, string issuer, string audience) {
    this.publicKey = normalizedPem(publicKey);
    this.issuer = issuer;
    this.audience = audience;
  }

  VerifiedIdentity verify(string token) {
    auto parts = token.split(".");
    if (parts.length != 3)
      throw new AuthenticationRequiredException("Not a JWT");
    Json header, claims;
    ubyte[] signature;
    try {
      header = part(parts[0]);
      claims = part(parts[1]);
      signature = Base64URLNoPadding.decode(parts[2].stripRight("="));
    } catch (Exception)
      throw new AuthenticationRequiredException("The token is malformed");

    // The algorithm is fixed here; the token does not get to choose "none" or HS256
    if (fieldString(header, "alg") != "RS256" || !signatureIsValid(parts[0] ~ "." ~ parts[1], signature))
      throw new AuthenticationRequiredException("The token signature is not valid");

    enum leeway = 60;
    auto now = Clock.currTime.toUnixTime;
    if (fieldLong(claims, "exp") + leeway < now)
      throw new AuthenticationRequiredException("The token has expired");
    if (fieldLong(claims, "nbf") > now + leeway)
      throw new AuthenticationRequiredException("The token is not valid yet");
    if (issuer.length && fieldString(claims, "iss") != issuer)
      throw new AuthenticationRequiredException("The token has another issuer");
    if (audience.length && !fieldStrings(claims, "aud").canFind(audience) && fieldString(claims, "aud") != audience)
      throw new AuthenticationRequiredException("The token is for another application");

    VerifiedIdentity identity;
    identity.tenant = fieldString(claims, "zid", fieldString(claims, "tenant"));
    identity.userName = fieldString(claims, "user_name", fieldString(claims, "preferred_username"));
    // Client-credentials tokens have no user, only the client
    identity.userId = fieldString(claims, "user_id", fieldString(claims, "sub", fieldString(claims, "client_id")));
    identity.scopes = fieldStrings(claims, "scope");
    if (identity.scopes.length == 0)
      identity.scopes = fieldString(claims, "scope").split(" ");
    return identity;
  }

  private static Json part(string encoded) {
    auto bytes = Base64URLNoPadding.decode(encoded.stripRight("="));
    auto json = parseJsonString((() @trusted => cast(string) bytes)());
    if (json.type != Json.Type.object)
      throw new AuditValidationException("not an object");
    return json;
  }

  private bool signatureIsValid(string signed, const ubyte[] signature) @trusted {
    auto bio = BIO_new_mem_buf(publicKey.ptr, cast(int) publicKey.length);
    scope (exit)
      BIO_free(bio);
    auto key = PEM_read_bio_PUBKEY(bio, null, null, null);
    if (key is null)
      throw new AuditLogException("AL_JWT_PUBLIC_KEY is not a PEM public key");
    scope (exit)
      EVP_PKEY_free(key);
    auto ctx = EVP_MD_CTX_new();
    scope (exit)
      EVP_MD_CTX_free(ctx);
    return EVP_DigestVerifyInit(ctx, null, EVP_sha256(), null, key) == 1
      && EVP_DigestVerify(ctx, signature.ptr, signature.length, signed.representation.ptr, signed.length) == 1;
  }

  /// Environment variables and VCAP_SERVICES often carry the key without line breaks.
  private static string normalizedPem(string key) {
    enum begin = "-----BEGIN PUBLIC KEY-----", end = "-----END PUBLIC KEY-----";
    auto text = key.replace("\\n", "\n").strip;
    if (!text.startsWith(begin) || !text.endsWith(end))
      return text;
    string base64;
    foreach (char c; text[begin.length .. $ - end.length])
      if (c > ' ')
        base64 ~= c;
    string lines;
    while (base64.length > 64) {
      lines ~= base64[0 .. 64] ~ "\n";
      base64 = base64[64 .. $];
    }
    return begin ~ "\n" ~ lines ~ base64 ~ "\n" ~ end ~ "\n";
  }
}
