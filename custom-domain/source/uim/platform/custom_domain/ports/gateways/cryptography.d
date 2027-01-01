/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven ports of keys and certificates (adapters in infrastructure/security).
module uim.platform.custom_domain.ports.gateways.cryptography;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface ICryptography {
  /// A new key pair with a signing request for the subject and the domains.
  GeneratedKey generateKey(string subject, const string[] domains, KeyAlgorithm algorithm);
  /// The public key of a signing request. Throws invalid if it is damaged or not signed by its own key.
  string requestFingerprint(string csrPem);
  /// Throws invalid if a certificate of the chain cannot be read.
  ChainFacts inspectChain(string certificatePem);
  /// A certificate that the key signs itself, with the names of the request (demo content, tests).
  string selfSign(const GeneratedKey key, long validFrom, long validTo);
}

/// Encrypts private keys for the storage.
interface IKeyVault {
  /// False without a configured secret: then no key can be sealed or opened.
  bool available();
  /// context: where the text belongs; it can only be opened with the same one.
  string seal(string text, string context);
  /// Throws if the text was changed, moved or sealed with another secret.
  string open(string sealedText, string context);
}
