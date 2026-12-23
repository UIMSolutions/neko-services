/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: one-way hashing of passwords (implemented in infrastructure/security).
module uim.platform.portal.ports.services.password;

@safe:

interface IPasswordHasher {
  string hash(string password);
  bool verify(string password, string encoded);
}
