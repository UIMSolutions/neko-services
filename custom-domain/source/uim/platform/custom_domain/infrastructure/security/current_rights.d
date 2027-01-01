/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Tokens of the built-in login prove who the caller is; what the caller may
/// do is looked up with every request. A changed role, a lock or a deletion
/// applies at once to REST, OData and the web console, not only after the
/// next login.
module uim.platform.custom_domain.infrastructure.security.current_rights;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class CurrentRightsVerifier : ITokenVerifier {
  protected ITokenVerifier inner;
  protected IManageUsers users;

  this(ITokenVerifier inner, IManageUsers users) {
    this.inner = inner;
    this.users = users;
  }

  bool verify(string token, out Json claims) {
    Json verified;
    if (!inner.verify(token, verified))
      return false;
    auto tenant = TenantId(textField(verified, "zid"));
    auto id = UserAccountId(textField(verified, "user_id"));
    if (!users.hasAccess(tenant, id))
      return false;
    auto user = users.getUser(tenant, id);
    verified["scope"] = textsJson(users.scopesOf(tenant, user));
    verified["roles"] = textsJson(user.roles);
    claims = verified;
    return true;
  }
}
