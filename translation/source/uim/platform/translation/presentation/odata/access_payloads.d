/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Validated payload → commands.
module uim.platform.translation.presentation.odata.access_payloads;

import std.traits : FieldNameTuple;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// The use case caller: with scope enforcement (HTTP with authentication)
/// the scopes of the token, otherwise a trusted caller (open mode).
Caller callerOf(const RequestContext ctx, bool enforce) {
  return enforce ? Caller.withScopes(ctx.actor, ctx.scopes) : Caller.system(ctx.actor);
}

/// The members of T present in the payload (PATCH semantics).
Changes!T changesOf(T)(Json p) @trusted {
  Changes!T c;
  static foreach (name; FieldNameTuple!T) {
    if (name in p) {
      alias M = typeof(__traits(getMember, c.values, name));
      static if (is(M == string))
        __traits(getMember, c.values, name) = textOf(p, name);
      else static if (is(M == bool))
        __traits(getMember, c.values, name) = boolOf(p, name);
      else static if (is(M == string[]))
        __traits(getMember, c.values, name) = listOf(p, name);
      else static if (is(M == long))
        __traits(getMember, c.values, name) = longOf(p, name);
      else
        static assert(false, "unsupported member type of " ~ T.stringof ~ "." ~ name);
      c.set(name);
    }
  }
  return c;
}

CreateCommand!TInput createCommandOf(TInput)(const RequestContext ctx, bool enforce, Json p) {
  return CreateCommand!TInput(tenantOf(ctx), callerOf(ctx, enforce), textOf(p, "id"), changesOf!TInput(p));
}

UpdateCommand!TInput updateCommandOf(TInput)(const RequestContext ctx, bool enforce, string key, Json p) {
  return UpdateCommand!TInput(tenantOf(ctx), callerOf(ctx, enforce), key, changesOf!TInput(p));
}

TranslateTextsRequest translateTextsRequest(const RequestContext ctx, bool enforce, Json p) {
  return TranslateTextsRequest(tenantOf(ctx), callerOf(ctx, enforce), textOf(p, "sourceLanguage"), textOf(p, "targetLanguage"),
    textsOf(p, "texts"), textOf(p, "provider"), textOf(p, "domainName"), textOf(p, "textType"));
}

TranslateDocumentRequest translateDocumentRequest(const RequestContext ctx, bool enforce, Json p) {
  auto type = textOf(p, "contentType");
  return TranslateDocumentRequest(tenantOf(ctx), callerOf(ctx, enforce), textOf(p, "sourceLanguage"), textOf(p, "targetLanguage"),
    textOf(p, "content"), type.length ? type : "text/plain", textOf(p, "provider"), textOf(p, "domainName"),
    textOf(p, "encoding"));
}

CreateUserRequest createUserRequest(const RequestContext ctx, Json p) {
  CreateUserRequest r;
  r.tenantId = tenantOf(ctx);
  r.actor = actorOf(ctx);
  r.id = textOf(p, "id");
  r.displayName = textOf(p, "displayName");
  r.email = textOf(p, "email");
  if (textOf(p, "language").length)
    r.language = textOf(p, "language");
  r.password = textOf(p, "password");
  r.roles = listOf(p, "roles");
  r.locked = boolOf(p, "locked");
  return r;
}

UpdateUserRequest updateUserRequest(const RequestContext ctx, string key, Json p) {
  UpdateUserRequest r;
  r.tenantId = tenantOf(ctx);
  r.actor = actorOf(ctx);
  r.id = key;
  r.displayName = textPatch(p, "displayName");
  r.email = textPatch(p, "email");
  r.language = textPatch(p, "language");
  if (textOf(p, "password").length) // empty keeps the current one
    r.password = textOf(p, "password");
  if ("roles" in p)
    r.roles = listOf(p, "roles");
  r.locked = boolPatch(p, "locked");
  return r;
}

/// Roles, scopes: an array, or a text split at new lines, commas and blanks.
string[] listOf(Json p, string key) @trusted {
  if (key in p && p[key].type == Json.Type.string)
    return p[key].get!string.splitter!(c => c == '\n' || c == ',' || c == ' ' || c == ';')
      .map!(s => s.strip.idup).filter!(s => s.length > 0).array;
  return textsOf(p, key);
}

///
unittest {
  auto t = changesOf!TenantInput(Json(["maxProjects": Json(25)]));
  assert(t.values.maxProjects == 25 && t.has("maxProjects") && !t.has("name"));
  assert(listOf(Json(["roles": Json("Viewer, Translator")]), "roles") == ["Viewer", "Translator"]);
  assert(callerOf(RequestContext.local("t", "local", "ada"), false).trusted);
}
