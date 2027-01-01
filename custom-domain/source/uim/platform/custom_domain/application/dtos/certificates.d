/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What the cryptography port answers, and certificates on their way to the server that terminates TLS.
module uim.platform.custom_domain.application.dtos.certificates;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// A new key pair. The private key must only leave the process sealed.
struct GeneratedKey {
  string privateKeyPem;
  string csrPem;
  string publicKeyFingerprint; /// SHA-256 of the public key, "AB:CD:…"
}

/// What a certificate chain says about itself.
struct ChainFacts {
  string publicKeyFingerprint; /// of the first certificate
  string[] names; /// DNS names of the first certificate (subject alternative names)
  size_t length; /// certificates
  bool linked; /// each certificate is signed by the next one
}

/// Everything the TLS server of a domain needs.
struct TlsBundle {
  string domainName;
  string certificatePem; /// the chain
  string privateKeyPem; /// "" if the service does not have it
  string clientCaPem; /// trusted client authorities; "" without client authentication
}
