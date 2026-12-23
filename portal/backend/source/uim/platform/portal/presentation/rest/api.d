/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// REST API /api/v1 (JSON). Authentication: POST /api/v1/auth/token, then
/// `Authorization: Bearer <token>`. Rights are checked by the use cases.
module uim.platform.portal.presentation.rest.api;

import std.algorithm : map;
import std.array : array;
import std.string : startsWith;
import vibe.core.log : logError;
import vibe.data.json;
import vibe.http.router : URLRouter;
import vibe.http.server;
import uim.platform.portal.domain;
import uim.platform.portal.application;
import uim.platform.portal.infrastructure;
import uim.platform.portal.presentation.http.headers : contentDisposition;

@safe:

class RestController {
  private Container c;
  enum base = "/api/v1";

  this(Container c) {
    this.c = c;
  }

  void registerRoutes(URLRouter r) {
    r.post(base ~ "/auth/token", &token);
    r.get(base ~ "/me", api((req, res, who) => res.writeJsonBody(principalJson(who))));
    r.get(base ~ "/rights", api((req, res, who) => res.writeJsonBody(serializeToJson(allRights.map!(x => cast(string) x).array))));

    r.get(base ~ "/sites", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.list(who)))));
    r.post(base ~ "/sites", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.create(who, siteBody(req))), 201)));
    r.get(base ~ "/sites/:id", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.get(who, SiteId(req.params["id"]))))));
    r.put(base ~ "/sites/:id", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.update(who, SiteId(req.params["id"]), siteBody(req))))));
    r.post(base ~ "/sites/:id/publish", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.publish(who, SiteId(req.params["id"]))))));
    r.post(base ~ "/sites/:id/unpublish", api((req, res, who) => res.writeJsonBody(serializeToJson(c.sites.unpublish(who, SiteId(req.params["id"]))))));
    r.delete_(base ~ "/sites/:id", api((req, res, who) { c.sites.remove(who, SiteId(req.params["id"])); res.writeVoidBody(); }));

    r.get(base ~ "/roles", api((req, res, who) => res.writeJsonBody(serializeToJson(c.roles.list(who)))));
    r.post(base ~ "/roles", api((req, res, who) => res.writeJsonBody(serializeToJson(c.roles.create(who, roleBody(req))), 201)));
    r.get(base ~ "/roles/:id", api((req, res, who) => res.writeJsonBody(serializeToJson(c.roles.get(who, RoleId(req.params["id"]))))));
    r.put(base ~ "/roles/:id", api((req, res, who) => res.writeJsonBody(serializeToJson(c.roles.update(who, RoleId(req.params["id"]), roleBody(req))))));
    r.delete_(base ~ "/roles/:id", api((req, res, who) { c.roles.remove(who, RoleId(req.params["id"])); res.writeVoidBody(); }));

    r.get(base ~ "/users", api((req, res, who) => res.writeJsonBody(Json(c.users.list(who).map!userJson.array))));
    r.post(base ~ "/users", api((req, res, who) => res.writeJsonBody(userJson(c.users.create(who, userBody(req))), 201)));
    r.get(base ~ "/users/:id", api((req, res, who) => res.writeJsonBody(userJson(c.users.get(who, UserId(req.params["id"]))))));
    r.put(base ~ "/users/:id", api((req, res, who) => res.writeJsonBody(userJson(c.users.update(who, UserId(req.params["id"]), userBody(req))))));
    r.delete_(base ~ "/users/:id", api((req, res, who) { c.users.remove(who, UserId(req.params["id"])); res.writeVoidBody(); }));

    r.get(base ~ "/files", api((req, res, who) => res.writeJsonBody(serializeToJson(c.files.list(who, req.query.get("folder", ""))))));
    r.post(base ~ "/files", api(&uploadFile));
    r.get(base ~ "/files/:id", api((req, res, who) => res.writeJsonBody(serializeToJson(c.files.get(who, FileId(req.params["id"]))))));
    r.get(base ~ "/files/:id/content", api(&downloadFile));
    r.delete_(base ~ "/files/:id", api((req, res, who) { c.files.remove(who, FileId(req.params["id"])); res.writeVoidBody(); }));
  }

  private void token(HTTPServerRequest req, HTTPServerResponse res) {
    try {
      auto j = req.json;
      auto who = c.auth.login(j["username"].opt!string, j["password"].opt!string);
      auto result = Json.emptyObject;
      result["access_token"] = c.jwt.issue(who.id.value);
      result["token_type"] = "Bearer";
      result["expires_in"] = c.jwt.ttl;
      res.writeJsonBody(result);
    }
    catch (PortalException e)
      writeError(res, e.status, e.msg);
    catch (Exception e)
      writeError(res, 400, "expected JSON {\"username\": …, \"password\": …}");
  }

  private alias ApiHandler = void delegate(HTTPServerRequest, HTTPServerResponse, Principal) @safe;

  private HTTPServerRequestDelegate api(ApiHandler handler) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
      try {
        auto header = req.headers.get("Authorization", "");
        TokenClaims claims;
        if (!header.startsWith("Bearer ") || !c.jwt.verify(header[7 .. $], claims))
          throw new UnauthorizedException("missing or invalid bearer token");
        handler(req, res, c.auth.principalOf(UserId(claims.subject)));
      }
      catch (PortalException e) {
        if (e.status == 401)
          res.headers["WWW-Authenticate"] = `Bearer realm="portal"`;
        writeError(res, e.status, e.msg);
      }
      catch (JSONException e)
        writeError(res, 400, "invalid JSON: " ~ e.msg);
      catch (Exception e) {
        logError("REST %s %s: %s", req.method, req.requestURI, e.msg);
        writeError(res, 500, "internal error");
      }
    };
  }

  private void uploadFile(HTTPServerRequest req, HTTPServerResponse res, Principal who) {
    import vibe.inet.webform : FilePart;

    auto part = req.files.get("file", FilePart.init);
    if (part.tempPath.empty)
      throw new ValidationException("multipart field 'file' is required", "error.fileMissing");
    auto content = () @trusted {
      import std.file : read;

      return cast(const(ubyte)[]) read(part.tempPath.toString);
    }();
    auto f = c.files.upload(who, FileUpload(part.filename.name, req.form.get("folder", ""),
        part.headers.get("Content-Type", ""), content));
    res.writeJsonBody(serializeToJson(f), 201);
  }

  private void downloadFile(HTTPServerRequest req, HTTPServerResponse res, Principal who) {
    ubyte[] content;
    auto f = c.files.download(who, FileId(req.params["id"]), content);
    res.headers["Content-Disposition"] = contentDisposition(f.name);
    res.headers["Content-Security-Policy"] = "sandbox; default-src 'none'";
    res.headers["ETag"] = `"` ~ f.sha256 ~ `"`;
    res.writeBody(content, f.contentType);
  }
}

private SiteInput siteBody(HTTPServerRequest req) {
  auto j = req.json;
  if (j.type != Json.Type.object)
    throw new ValidationException("expected a JSON object");
  return SiteInput(j["name"].opt!string, j["slug"].opt!string, j["description"].opt!string,
    j["defaultLocale"].opt!string("en"));
}

private RoleInput roleBody(HTTPServerRequest req) @trusted {
  auto j = req.json;
  if (j.type != Json.Type.object)
    throw new ValidationException("expected a JSON object");
  RoleInput input;
  input.name = j["name"].opt!string;
  input.description = j["description"].opt!string;
  if (j["rights"].type == Json.Type.array)
    foreach (v; j["rights"]) {
      Right r;
      if (!tryParseRight(v.opt!string, r))
        throw new ValidationException("unknown right " ~ v.toString);
      input.rights ~= r;
    }
  return input;
}

private UserInput userBody(HTTPServerRequest req) @trusted {
  auto j = req.json;
  if (j.type != Json.Type.object)
    throw new ValidationException("expected a JSON object");
  UserInput input;
  input.username = j["username"].opt!string;
  input.displayName = j["displayName"].opt!string;
  input.email = j["email"].opt!string;
  input.password = j["password"].opt!string;
  input.locale = j["locale"].opt!string("en");
  input.active = j["active"].opt!bool(true);
  if (j["roleIds"].type == Json.Type.array)
    foreach (v; j["roleIds"])
      input.roleIds ~= RoleId(v.opt!string);
  return input;
}

/// Users without the password hash.
Json userJson(User u) {
  auto j = Json.emptyObject;
  j["id"] = u.id.value;
  j["username"] = u.username;
  j["displayName"] = u.displayName;
  j["email"] = u.email;
  j["roleIds"] = Json(u.roleIds.map!(r => Json(r.value)).array);
  j["locale"] = u.locale;
  j["active"] = u.active;
  j["createdAt"] = u.createdAt;
  j["updatedAt"] = u.updatedAt;
  j["lastLoginAt"] = u.lastLoginAt;
  return j;
}

Json principalJson(Principal p) {
  auto j = Json.emptyObject;
  j["id"] = p.id.value;
  j["username"] = p.username;
  j["displayName"] = p.displayName;
  j["locale"] = p.locale;
  j["roles"] = serializeToJson(p.roleNames);
  j["rights"] = Json(p.rights.map!(r => Json(cast(string) r)).array);
  return j;
}

void writeError(HTTPServerResponse res, int status, string message) {
  auto j = Json.emptyObject;
  j["error"] = Json.emptyObject;
  j["error"]["code"] = status;
  j["error"]["message"] = message;
  res.writeJsonBody(j, status);
}
