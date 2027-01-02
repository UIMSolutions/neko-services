/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Strongly-typed identifiers. TenantId, UserId and ApplicationId come from the
/// platform base types.
module neko.services.authentication.domain.types.ids;

import neko.services.authentication;
import uim.foundation.core.datatypes.identifiers.typed : StringId;

mixin(ShowModule!());

@safe:

/// Identifier of a user group.
alias GroupId = StringId!"";

/// Identifier of an authorization policy.
alias PolicyId = StringId!"";

/// Identifier of an authenticated session.
alias SessionId = StringId!"";

/// Identifier of an issued token.
alias TokenId = StringId!"";

/// Identifier of a risk-based authentication rule.
alias RiskRuleId = StringId!"";

/// Identifier of a corporate / external identity provider configuration.
alias IdpConfigId = StringId!"";
