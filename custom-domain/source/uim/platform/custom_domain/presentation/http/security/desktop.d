/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The session of the desktop window.
///
/// Every program of the computer can reach the loopback port. The window
/// therefore opens an address with a key that works once and gets a session
/// token in return; requests without the token are refused.
module uim.platform.custom_domain.presentation.http.security.desktop;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class DesktopSession {
  string user; /// the user of the operating system
  private string key;
  private string token;

  this(string user) {
    this.user = isValidId(user) ? user : "user";
    key = randomToken();
  }

  /// The key for the address of the window.
  string entryKey() const {
    return key;
  }

  /// Exchange the key for the session token ("" if it is wrong or used).
  string enter(string given) {
    if (key.length == 0 || !sameSecret(given, key))
      return "";
    key = "";
    token = randomToken();
    return token;
  }

  bool accepts(string given) const {
    return token.length > 0 && sameSecret(given, token);
  }
}

/// Compares in constant time.
bool sameSecret(string a, string b) pure nothrow {
  if (a.length != b.length)
    return false;
  uint different;
  foreach (i; 0 .. a.length)
    different |= a[i] ^ b[i];
  return different == 0;
}

///
unittest {
  auto s = new DesktopSession("ada");
  auto key = s.entryKey;
  assert(!s.accepts("") && s.enter("x") == "" && s.enter("") == "");
  auto token = s.enter(key);
  assert(token.length > 30 && s.accepts(token) && !s.accepts(key) && s.enter(key) == "" && s.enter("") == "");
  assert(new DesktopSession("ä b").user == "user");
}
