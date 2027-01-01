/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Keys, signing requests and certificate chains with OpenSSL 3 (libcrypto).
/// Only the functions used here are declared; all of them are functions of the library, not macros of its headers.
module uim.platform.custom_domain.infrastructure.security.openssl;

import core.stdc.config : c_long;
import std.digest.sha : sha256Of;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private extern (C) nothrow @nogc @system {
  struct BIO;
  struct EVP_PKEY;
  struct EVP_MD;
  struct X509;
  struct X509_REQ;
  struct X509_NAME;
  struct X509_EXTENSION;
  struct ASN1_STRING;
  struct OPENSSL_STACK;

  void ERR_clear_error();
  BIO* BIO_new(const void* type);
  const(void)* BIO_s_mem();
  BIO* BIO_new_mem_buf(const void* data, int length);
  size_t BIO_ctrl_pending(BIO*);
  int BIO_read(BIO*, void* data, int length);
  int BIO_free(BIO*);

  EVP_PKEY* EVP_PKEY_Q_keygen(void* context, const char* properties, const char* type, ...);
  void EVP_PKEY_free(EVP_PKEY*);
  const(EVP_MD)* EVP_sha256();
  int i2d_PUBKEY(const EVP_PKEY*, ubyte** data);
  int PEM_write_bio_PrivateKey(BIO*, const EVP_PKEY*, const void* cipher, const ubyte* pass, int length, void* callback, void* user);
  EVP_PKEY* PEM_read_bio_PrivateKey(BIO*, EVP_PKEY**, void* callback, void* user);

  X509_REQ* X509_REQ_new();
  void X509_REQ_free(X509_REQ*);
  int X509_REQ_set_version(X509_REQ*, c_long);
  int X509_REQ_set_pubkey(X509_REQ*, EVP_PKEY*);
  X509_NAME* X509_REQ_get_subject_name(const X509_REQ*);
  EVP_PKEY* X509_REQ_get0_pubkey(X509_REQ*);
  int X509_REQ_add_extensions(X509_REQ*, const OPENSSL_STACK*);
  OPENSSL_STACK* X509_REQ_get_extensions(X509_REQ*);
  int X509_REQ_sign(X509_REQ*, EVP_PKEY*, const EVP_MD*);
  int X509_REQ_verify(X509_REQ*, EVP_PKEY*);
  int PEM_write_bio_X509_REQ(BIO*, const X509_REQ*);
  X509_REQ* PEM_read_bio_X509_REQ(BIO*, X509_REQ**, void* callback, void* user);

  int X509_NAME_add_entry_by_txt(X509_NAME*, const char* field, int type, const ubyte* data, int length, int location, int set);
  X509_EXTENSION* X509V3_EXT_conf_nid(void* conf, void* context, int nid, const char* value);
  void X509_EXTENSION_free(X509_EXTENSION*);
  void GENERAL_NAMES_free(OPENSSL_STACK*);
  void* GENERAL_NAME_get0_value(const void* name, int* type);
  int ASN1_STRING_length(const ASN1_STRING*);
  const(ubyte)* ASN1_STRING_get0_data(const ASN1_STRING*);

  OPENSSL_STACK* OPENSSL_sk_new_null();
  int OPENSSL_sk_push(OPENSSL_STACK*, const void*);
  int OPENSSL_sk_num(const OPENSSL_STACK*);
  void* OPENSSL_sk_value(const OPENSSL_STACK*, int);
  void OPENSSL_sk_free(OPENSSL_STACK*);

  X509* X509_new();
  void X509_free(X509*);
  X509* PEM_read_bio_X509(BIO*, X509**, void* callback, void* user);
  int PEM_write_bio_X509(BIO*, const X509*);
  EVP_PKEY* X509_get0_pubkey(const X509*);
  void* X509_get_ext_d2i(const X509*, int nid, int* critical, int* index);
  int X509_check_issued(X509* issuer, X509* subject);
  int X509_verify(X509*, EVP_PKEY*);
  int X509_set_version(X509*, c_long);
  ASN1_STRING* X509_get_serialNumber(X509*);
  int ASN1_INTEGER_set_uint64(ASN1_STRING*, ulong);
  ASN1_STRING* X509_getm_notBefore(const X509*);
  ASN1_STRING* X509_getm_notAfter(const X509*);
  ASN1_STRING* ASN1_TIME_set(ASN1_STRING*, c_long time);
  int X509_set_subject_name(X509*, const X509_NAME*);
  int X509_set_issuer_name(X509*, const X509_NAME*);
  int X509_set_pubkey(X509*, EVP_PKEY*);
  int X509_add_ext(X509*, X509_EXTENSION*, int location);
  int X509_sign(X509*, EVP_PKEY*, const EVP_MD*);
}

private enum int subjectAltName = 85, dnsName = 2, utf8Text = 0x1000;

/// Most certificates of a chain.
private enum size_t maxChainLength = 20;

/// The library refused something that the callers had checked.
private void must(bool done) @trusted {
  if (!done) {
    ERR_clear_error();
    throw new Exception("OpenSSL: the operation failed");
  }
}

private T* must(T)(T* p) {
  must(p !is null);
  return p;
}

private CustomDomainException unreadable(string field, string label) @trusted {
  ERR_clear_error();
  return CustomDomainException.invalid("error.pem", "@field." ~ field, label);
}

private string written(scope int delegate(BIO*) @system write) @system {
  auto bio = must(BIO_new(BIO_s_mem()));
  scope (exit)
    BIO_free(bio);
  must(write(bio) == 1);
  auto text = new char[BIO_ctrl_pending(bio)];
  must(text.length > 0 && BIO_read(bio, text.ptr, cast(int) text.length) == text.length);
  return text.idup;
}

private BIO* reader(string text) @system {
  enforce(text.length <= 1 << 20, "PEM text too long");
  return must(BIO_new_mem_buf(text.ptr, cast(int) text.length));
}

private string fingerprintOf(const EVP_PKEY* key) @system {
  auto length = i2d_PUBKEY(key, null);
  must(length > 0);
  auto der = new ubyte[length];
  auto p = der.ptr;
  must(i2d_PUBKEY(key, &p) == length);
  return sha256Of(der)[].map!(b => format("%02X", b)).join(":");
}

class OpenSslCryptography : ICryptography {
  GeneratedKey generateKey(string subject, const string[] domains, KeyAlgorithm algorithm) @trusted {
    auto attributes = parseSubject(subject);
    foreach (d; domains)
      requireDomainName(d); // they become part of an expression below
    EVP_PKEY* key;
    final switch (algorithm) {
    case KeyAlgorithm.rsa2048, KeyAlgorithm.rsa4096:
      key = EVP_PKEY_Q_keygen(null, null, "RSA", cast(size_t) keySizeOf(algorithm));
      break;
    case KeyAlgorithm.ecdsaP256:
      key = EVP_PKEY_Q_keygen(null, null, "EC", "P-256".ptr);
      break;
    case KeyAlgorithm.ecdsaP384:
      key = EVP_PKEY_Q_keygen(null, null, "EC", "P-384".ptr);
      break;
    }
    must(key);
    scope (exit)
      EVP_PKEY_free(key);

    auto request = must(X509_REQ_new());
    scope (exit)
      X509_REQ_free(request);
    must(X509_REQ_set_version(request, 0) == 1 && X509_REQ_set_pubkey(request, key) == 1);
    auto name = X509_REQ_get_subject_name(request);
    foreach (a; attributes)
      if (X509_NAME_add_entry_by_txt(name, a.type.toStringz, utf8Text, cast(const(ubyte)*) a.value.ptr, cast(int) a.value.length, -1, 0) != 1) {
        ERR_clear_error(); // for example a CN with more than 64 characters
        throw CustomDomainException.invalid("error.importValue", "@field.subject", subject);
      }
    auto names = must(X509V3_EXT_conf_nid(null, null, subjectAltName, domains.map!(d => "DNS:" ~ d).join(",").toStringz));
    scope (exit)
      X509_EXTENSION_free(names);
    auto extensions = must(OPENSSL_sk_new_null());
    scope (exit)
      OPENSSL_sk_free(extensions);
    must(OPENSSL_sk_push(extensions, names) > 0 && X509_REQ_add_extensions(request, extensions) == 1);
    must(X509_REQ_sign(request, key, EVP_sha256()) > 0);

    GeneratedKey g;
    g.privateKeyPem = written(bio => PEM_write_bio_PrivateKey(bio, key, null, null, 0, null, null));
    g.csrPem = written(bio => PEM_write_bio_X509_REQ(bio, request));
    g.publicKeyFingerprint = fingerprintOf(key);
    return g;
  }

  string requestFingerprint(string csrPem) @trusted {
    auto bio = reader(csrPem);
    scope (exit)
      BIO_free(bio);
    auto request = PEM_read_bio_X509_REQ(bio, null, null, null);
    if (request is null)
      throw unreadable("csrPem", "CERTIFICATE REQUEST");
    scope (exit)
      X509_REQ_free(request);
    auto key = X509_REQ_get0_pubkey(request);
    if (key is null || X509_REQ_verify(request, key) != 1)
      throw unreadable("csrPem", "CERTIFICATE REQUEST");
    return fingerprintOf(key);
  }

  ChainFacts inspectChain(string certificatePem) @trusted {
    X509*[] chain;
    scope (exit)
      foreach (c; chain)
        X509_free(c);
    auto bio = reader(certificatePem);
    scope (exit)
      BIO_free(bio);
    while (auto c = PEM_read_bio_X509(bio, null, null, null))
      chain ~= c;
    ERR_clear_error(); // the end of the text
    // a certificate that cannot be read ends the loop like the end of the text does
    if (chain.length == 0 || chain.length > maxChainLength || chain.length != certificatePem.count("-----BEGIN CERTIFICATE-----"))
      throw unreadable("certificatePem", "CERTIFICATE");

    ChainFacts f;
    f.length = chain.length;
    auto key = X509_get0_pubkey(chain[0]);
    if (key is null)
      throw unreadable("certificatePem", "CERTIFICATE");
    f.publicKeyFingerprint = fingerprintOf(key);
    f.linked = true;
    foreach (i; 1 .. chain.length) {
      auto issuer = X509_get0_pubkey(chain[i]);
      if (issuer is null || X509_check_issued(chain[i], chain[i - 1]) != 0 || X509_verify(chain[i - 1], issuer) != 1)
        f.linked = false;
    }
    if (auto names = cast(OPENSSL_STACK*) X509_get_ext_d2i(chain[0], subjectAltName, null, null)) {
      scope (exit)
        GENERAL_NAMES_free(names);
      foreach (i; 0 .. OPENSSL_sk_num(names)) {
        int type;
        auto value = cast(ASN1_STRING*) GENERAL_NAME_get0_value(OPENSSL_sk_value(names, i), &type);
        if (type != dnsName || value is null)
          continue;
        auto text = (cast(const(char)*) ASN1_STRING_get0_data(value))[0 .. ASN1_STRING_length(value)].idup;
        if (isDomainName(text))
          f.names ~= text;
      }
    }
    ERR_clear_error();
    return f;
  }

  string selfSign(const GeneratedKey pair, long validFrom, long validTo) @trusted {
    return sign(pair.csrPem, pair.privateKeyPem, "", validFrom, validTo);
  }

  /// issuerPem: certificate of the authority that owns the key; "" = signed by itself.
  string sign(string csrPem, string privateKeyPem, string issuerPem, long validFrom, long validTo) @trusted {
    auto requestText = reader(csrPem), keyText = reader(privateKeyPem);
    scope (exit) {
      BIO_free(requestText);
      BIO_free(keyText);
    }
    auto request = must(PEM_read_bio_X509_REQ(requestText, null, null, null));
    scope (exit)
      X509_REQ_free(request);
    auto key = must(PEM_read_bio_PrivateKey(keyText, null, null, null));
    scope (exit)
      EVP_PKEY_free(key);
    X509* issuer;
    if (issuerPem.length) {
      auto text = reader(issuerPem);
      scope (exit)
        BIO_free(text);
      issuer = must(PEM_read_bio_X509(text, null, null, null));
    }
    scope (exit)
      X509_free(issuer);

    auto c = must(X509_new());
    scope (exit)
      X509_free(c);
    auto serial = secureRandomBytes(8).fold!((a, b) => a << 8 | b)(0UL) >> 1 | 1;
    static c_long unix(long stdTime) {
      return cast(c_long) SysTime(stdTime, UTC()).toUnixTime;
    }

    auto subject = X509_REQ_get_subject_name(request);
    must(X509_set_version(c, 2) == 1 && ASN1_INTEGER_set_uint64(X509_get_serialNumber(c), serial) == 1);
    must(ASN1_TIME_set(X509_getm_notBefore(c), unix(validFrom)) !is null && ASN1_TIME_set(X509_getm_notAfter(c), unix(validTo)) !is null);
    must(X509_set_subject_name(c, subject) == 1 && X509_set_pubkey(c, X509_REQ_get0_pubkey(request)) == 1);
    must(X509_set_issuer_name(c, issuer is null ? subject : X509_get_subject_name(issuer)) == 1);
    if (auto extensions = X509_REQ_get_extensions(request)) {
      scope (exit)
        OPENSSL_sk_free(extensions);
      foreach (i; 0 .. OPENSSL_sk_num(extensions)) {
        auto e = cast(X509_EXTENSION*) OPENSSL_sk_value(extensions, i);
        scope (exit)
          X509_EXTENSION_free(e);
        must(X509_add_ext(c, e, -1) == 1);
      }
    }
    must(X509_sign(c, key, EVP_sha256()) > 0);
    return written(bio => PEM_write_bio_X509(bio, c));
  }
}

private extern (C) nothrow @nogc @system X509_NAME* X509_get_subject_name(const X509*);

/// Every algorithm: key, request, certificate belong together.
unittest {
  import std.traits : EnumMembers;

  auto crypto = new OpenSslCryptography;
  auto now = nowStdTime();
  foreach (a; [EnumMembers!KeyAlgorithm].filter!(a => a != KeyAlgorithm.rsa4096)) { // slow, and only another number
    auto k = crypto.generateKey(`CN=shop.example.com, O=Müller\, Inc.`, ["shop.example.com", "*.example.org"], a);
    assert(k.privateKeyPem.startsWith("-----BEGIN PRIVATE KEY-----") && k.publicKeyFingerprint.length == 95);
    assert(crypto.requestFingerprint(k.csrPem) == k.publicKeyFingerprint);
    auto pem = crypto.selfSign(k, now, plusDays(now, 10));
    auto f = crypto.inspectChain(pem);
    assert(f == ChainFacts(k.publicKeyFingerprint, ["shop.example.com", "*.example.org"], 1, true));
    auto info = readCertificate(pem, "certificatePem");
    assert(info.subject == "CN=shop.example.com, O=Müller, Inc." && info.validTo > info.validFrom);
  }
}

/// Chains: order and signatures; damaged texts.
unittest {
  auto crypto = new OpenSslCryptography;
  auto now = nowStdTime(), end = plusDays(now, 10);
  auto root = crypto.generateKey("CN=Root", ["root.example.com"], KeyAlgorithm.ecdsaP256);
  auto rootPem = crypto.selfSign(root, now, end);
  auto leaf = crypto.generateKey("CN=leaf", ["a.example.com"], KeyAlgorithm.ecdsaP256);
  auto leafPem = crypto.sign(leaf.csrPem, root.privateKeyPem, rootPem, now, end);
  auto f = crypto.inspectChain(leafPem ~ rootPem);
  assert(f.linked && f.length == 2 && f.publicKeyFingerprint == leaf.publicKeyFingerprint);
  assert(!crypto.inspectChain(rootPem ~ leafPem).linked, "wrong order");
  // the right name, but another key
  auto impostor = crypto.generateKey("CN=Root", ["root.example.com"], KeyAlgorithm.ecdsaP256);
  assert(!crypto.inspectChain(leafPem ~ crypto.selfSign(impostor, now, end)).linked);

  auto damaged = leafPem ~ "-----BEGIN CERTIFICATE-----\nMIIBszCCAVmg\n-----END CERTIFICATE-----\n";
  foreach (bad; ["", "no pem", damaged])
    assert(failsWith(CustomDomainErrorKind.invalid, () { crypto.inspectChain(bad); }));
  foreach (bad; ["", leafPem, "-----BEGIN CERTIFICATE REQUEST-----\nAAAA\n-----END CERTIFICATE REQUEST-----\n"])
    assert(failsWith(CustomDomainErrorKind.invalid, () { crypto.requestFingerprint(bad); }));
  foreach (bad; ["shop", "CN=" ~ "x".replicate(65)])
    assert(failsWith(CustomDomainErrorKind.invalid, () { crypto.generateKey(bad, ["a.example.com"], KeyAlgorithm.ecdsaP256); }));
  assert(crypto.inspectChain(demoCertificatePem).names.length == 0, "a CN is no host name (RFC 9525)");
}
