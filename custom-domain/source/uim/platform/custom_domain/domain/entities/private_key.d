/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The registration of a key pair: subject, domains, algorithm and the
/// certificate signing request. The private key itself is never stored.
module uim.platform.custom_domain.domain.entities.private_key;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct PrivateKey {
  mixin TenantEntity!PrivateKeyId;

  string subject; /// distinguished name, e.g. "CN=*.example.com, O=ACME"
  string[] domains;
  KeyAlgorithm algorithm = KeyAlgorithm.rsa2048;
  KeyStatus status = KeyStatus.active;
  long keySize; /// bits, follows from the algorithm
  string csrPem;
  string publicKeyFingerprint;

  @property string name() const {
    return subject;
  }

  void validate() const {
    requireId(id.value, "id");
    requireText(subject, "subject");
    requireMaxLength(subject, 1000, "subject");
    if (domains.length == 0)
      throw CustomDomainException.invalid("error.required", "@field.domains");
    foreach (d; domains)
      requireDomainName(d);
    if (csrPem.length)
      pemBlock(csrPem, "CERTIFICATE REQUEST", "csrPem");
    if (csrPem.canFind("PRIVATE KEY"))
      throw CustomDomainException.invalid("error.privateKeyPem");
  }
}
