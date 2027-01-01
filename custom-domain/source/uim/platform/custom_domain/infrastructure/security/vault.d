/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Encrypts private keys with AES-256-GCM (OpenSSL). Stored form: "v1.<nonce, ciphertext and tag, b64url>".
/// The key is derived from the configured secret; the context is authenticated, not stored.
module uim.platform.custom_domain.infrastructure.security.vault;

import std.base64 : Base64URLNoPadding;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private extern (C) nothrow @nogc @system {
  struct EVP_CIPHER_CTX;
  EVP_CIPHER_CTX* EVP_CIPHER_CTX_new();
  void EVP_CIPHER_CTX_free(EVP_CIPHER_CTX*);
  const(void)* EVP_aes_256_gcm();
  int EVP_CipherInit_ex(EVP_CIPHER_CTX*, const void* cipher, void* engine, const ubyte* key, const ubyte* nonce, int encrypt);
  int EVP_CipherUpdate(EVP_CIPHER_CTX*, ubyte* output, int* written, const ubyte* input, int length);
  int EVP_CipherFinal_ex(EVP_CIPHER_CTX*, ubyte* output, int* written);
  int EVP_CIPHER_CTX_ctrl(EVP_CIPHER_CTX*, int type, int argument, void* data);
}

private enum int getTag = 0x10, setTag = 0x11;
private enum size_t nonceLength = 12, tagLength = 16;
private enum string vaultVersion = "v1.";

class AesKeyVault : IKeyVault {
  private ubyte[32] key;
  private bool usable;

  /// secret "": not available.
  this(string secret) @trusted {
    usable = secret.length > 0;
    auto mac = HMAC!SHA256(cast(const(ubyte)[]) secret);
    mac.put(cast(const(ubyte)[]) "uim-custom-domain private keys v1");
    key = mac.finish();
  }

  bool available() {
    return usable;
  }

  string seal(string text, string context) @trusted {
    enforce(usable, "the key vault has no secret");
    auto nonce = secureRandomBytes(nonceLength);
    ubyte[tagLength] tag;
    auto sealedText = run(true, nonce, cast(const(ubyte)[]) text, context, tag);
    return vaultVersion ~ Base64URLNoPadding.encode(nonce ~ sealedText ~ tag[]).idup;
  }

  string open(string sealedText, string context) @trusted {
    enforce(usable, "the key vault has no secret");
    enforce(sealedText.startsWith(vaultVersion), "unknown form of an encrypted private key");
    auto data = Base64URLNoPadding.decode(sealedText[vaultVersion.length .. $]);
    enforce(data.length > nonceLength + tagLength, "an encrypted private key is damaged");
    ubyte[tagLength] tag = data[$ - tagLength .. $];
    return cast(string) run(false, data[0 .. nonceLength], data[nonceLength .. $ - tagLength], context, tag);
  }

  private ubyte[] run(bool encrypt, const ubyte[] nonce, const ubyte[] input, string context, ref ubyte[tagLength] tag) @system {
    auto c = EVP_CIPHER_CTX_new();
    enforce(c !is null, "OpenSSL: no memory");
    scope (exit)
      EVP_CIPHER_CTX_free(c);
    auto output = new ubyte[input.length];
    ubyte[tagLength] rest;
    int n;
    auto done = EVP_CipherInit_ex(c, EVP_aes_256_gcm(), null, key.ptr, nonce.ptr, encrypt) == 1
      && EVP_CipherUpdate(c, null, &n, cast(const(ubyte)*) context.ptr, cast(int) context.length) == 1
      && EVP_CipherUpdate(c, output.ptr, &n, input.ptr, cast(int) input.length) == 1
      && (encrypt || EVP_CIPHER_CTX_ctrl(c, setTag, tagLength, tag.ptr) == 1)
      && EVP_CipherFinal_ex(c, rest.ptr, &n) == 1
      && (!encrypt || EVP_CIPHER_CTX_ctrl(c, getTag, tagLength, tag.ptr) == 1);
    enforce(done, encrypt ? "a private key could not be encrypted"
        : "a private key cannot be decrypted: " ~ configEnvPrefix ~ "_KEY_SECRET is not the secret that it was encrypted with, or it was changed");
    return output;
  }
}

///
unittest {
  import std.exception : assertThrown;

  auto vault = new AesKeyVault("0123456789abcdef0123456789abcdef");
  auto s = vault.seal("the key", "acme/k1");
  assert(vault.open(s, "acme/k1") == "the key" && !s.canFind("the key") && s != vault.seal("the key", "acme/k1"));
  assertThrown(vault.open(s, "other/k1"));
  assertThrown(vault.open(s[0 .. $ - 2] ~ (s[$ - 2] == 'A' ? "B" : "A") ~ s[$ - 1], "acme/k1"));
  assertThrown(vault.open("v1.AAAA", "acme/k1"));
  assertThrown(new AesKeyVault("another secret").open(s, "acme/k1"));
  assert(!new AesKeyVault("").available);
  assertThrown(new AesKeyVault("").seal("x", ""));
}
