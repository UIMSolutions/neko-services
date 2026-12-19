/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Strongly typed identifiers of the Identity Directory aggregates.
/// (TenantId and UserId — the acting user — come from uim-framework.)
module neko.services.directory.domain.types.ids;

import neko.services.directory;

mixin(ShowModule!());

@safe:

struct DirectoryUserId { mixin IdTemplate!DirectoryUserId; }
struct GroupId { mixin IdTemplate!GroupId; }
struct SchemaId { mixin IdTemplate!SchemaId; }
struct PasswordPolicyId { mixin IdTemplate!PasswordPolicyId; }
struct ApiClientId { mixin IdTemplate!ApiClientId; }
struct AuditEventId { mixin IdTemplate!AuditEventId; }


unittest {
    DirectoryUserId user = DirectoryUserId("external-user");
    assert(user.toString() == "external-user" && !user.isNull());
    user = "updated-user";
    assert(user.toString() == "updated-user");
    assert(GroupId.init.isNull());
    static assert(!is(DirectoryUserId == GroupId));
}
