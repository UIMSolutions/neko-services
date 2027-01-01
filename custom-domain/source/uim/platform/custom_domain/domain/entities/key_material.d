/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The private key of a key pair that the service generated, encrypted. It is kept apart from the key
/// pair, so that nothing that shows, searches or exports key pairs can touch it.
module uim.platform.custom_domain.domain.entities.key_material;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// Its id is that of the key pair.
struct KeyMaterial {
  mixin TenantEntity!PrivateKeyId;

  string sealedKey; /// see ports.gateways.cryptography : IKeyVault

  void validate() const {
    requireId(id.value, "id");
    requireText(sealedKey, "keyId");
    if (sealedKey.canFind("PRIVATE KEY")) // never stored readable
      throw CustomDomainException.invalid("error.privateKeyPem");
  }
}
