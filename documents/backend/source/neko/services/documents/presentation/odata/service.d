/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Read-only OData v4 service for SAP Fiori elements and analytics clients.
///
///   GET {odata}/                      service document          (public)
///   GET {odata}/$metadata             CSDL                      (public)
///   GET {odata}/<Set>[?$filter&$orderby&$top&$skip&$count&$select]
///   GET {odata}/<Set>/$count
///   GET {odata}/<Set>('<key>')
///
/// Entity sets: Repositories, Folders, Documents, DocumentVersions, Shares,
/// Permissions, Favorites — always filtered by the caller's permissions.
/// Changes go through the REST API ({api}).
module neko.services.documents.presentation.odata.service;

import std.algorithm : canFind, map;
import std.array : appender, array;
import std.conv : to;
import std.string : indexOf, startsWith, endsWith;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import vibe.textfilter.urlencode : urlDecode;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;
import neko.services.documents.presentation.odata.model;
import neko.services.documents.presentation.odata.query;

@safe:

enum schemaNamespace = "neko.services.documents";

alias Fetcher = Json[] delegate(const Principal p, bool int64AsString) @safe;

struct EntitySet {
  string name;
  string typeName;
  string key;
  EdmProperty[] properties;
  Fetcher fetch;
}

class DocumentsODataService {
  private EntitySet[] sets;
  private RequestAuthenticator auth;
  private string basePath;
  private string metadataXml;

  this(RequestAuthenticator auth, string basePath, IRepositoryUseCase repositories, IFolderUseCase folders,
      IDocumentUseCase documents, IVersionUseCase versions, IShareUseCase shares, IPermissionUseCase permissions,
      IFavoriteUseCase favorites) {
    this.auth = auth;
    this.basePath = basePath;

    sets ~= entitySet!RepositoryView("Repositories", "Repository", (const Principal p) => repositories.list(p));
    sets ~= entitySet!FolderView("Folders", "Folder", (const Principal p) => folders.list(p, "", "", true));
    sets ~= entitySet!DocumentView("Documents", "Document", (const Principal p) {
      DocumentQuery q;
      q.includeArchived = true;
      q.limit = 0;
      return documents.search(p, q).items;
    });
    sets ~= entitySet!VersionView("DocumentVersions", "DocumentVersion", (const Principal p) => versions.listAll(p));
    sets ~= entitySet!ShareView("Shares", "Share", (const Principal p) => shares.list(p, ""));
    sets ~= entitySet!PermissionView("Permissions", "Permission", (const Principal p) => permissions.list(p, "", ""));
    sets ~= entitySet!FavoriteView("Favorites", "Favorite", (const Principal p) => favorites.list(p));
    metadataXml = buildMetadata();
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &serviceDocument);
    router.get(basePath ~ "/", &serviceDocument);
    router.get(basePath ~ "/$metadata", &metadata);
    router.get(basePath ~ "/*", &dispatch);
  }

  private EntitySet entitySet(T)(string name, string typeName, T[] delegate(const Principal) @safe source) {
    auto props = edmProperties!T("id");
    return EntitySet(name, typeName, "id", props,
      (const Principal p, bool i64) => source(p).map!(v => toEntity(v, props, i64)).array);
  }

  void serviceDocument(HTTPServerRequest req, HTTPServerResponse res) {
    auto value = Json.emptyArray;
    foreach (s; sets) {
      auto j = Json.emptyObject;
      j["name"] = s.name;
      j["kind"] = "EntitySet";
      j["url"] = s.name;
      value ~= j;
    }
    auto body = Json.emptyObject;
    body["@odata.context"] = basePath ~ "/$metadata";
    body["value"] = value;
    odataHeaders(res, false);
    res.writeJsonBody(body, 200, res.headers["Content-Type"]);
  }

  void metadata(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["OData-Version"] = "4.0";
    res.writeBody(metadataXml, "application/xml");
  }

  void dispatch(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () @trusted {
      auto path = urlDecode(req.requestPath.toString);
      if (!path.startsWith(basePath ~ "/"))
        throw new NotFoundException("Resource", path);
      auto resource = path[basePath.length + 1 .. $];

      bool countOnly = resource.endsWith("/$count");
      if (countOnly)
        resource = resource[0 .. $ - "/$count".length];

      string key;
      auto paren = resource.indexOf('(');
      if (paren > 0 && resource.endsWith(")")) {
        key = resource[paren + 1 .. $ - 1];
        auto eq = key.indexOf('=');
        if (eq >= 0)
          key = key[eq + 1 .. $];
        if (key.length >= 2 && key[0] == '\'' && key[$ - 1] == '\'')
          key = key[1 .. $ - 1];
        resource = resource[0 .. paren];
      }

      EntitySet* set;
      foreach (ref s; sets)
        if (s.name == resource)
          set = &s;
      if (set is null)
        throw new NotFoundException("Entity set", resource);

      auto principal = auth.require(req);
      bool i64 = int64AsString(req);
      auto rows = set.fetch(principal, i64);

      if (key.length > 0) {
        foreach (r; rows)
          if (r[set.key].type == Json.Type.string && r[set.key].get!string == key) {
            r["@odata.context"] = "$metadata#" ~ set.name ~ "/$entity";
            odataHeaders(res, i64);
            res.writeJsonBody(r, 200, res.headers["Content-Type"]);
            return;
          }
        throw new NotFoundException(set.typeName, key);
      }

      auto p = req.query;
      auto q = parseQuery(p.get("$filter", ""), p.get("$orderby", ""), p.get("$top", ""),
          p.get("$skip", ""), p.get("$count", ""), p.get("$select", ""));
      size_t total;
      auto page = applyQuery(rows, q, total);

      if (countOnly) {
        res.headers["OData-Version"] = "4.0";
        res.writeBody(total.to!string, "text/plain");
        return;
      }

      if (q.select.length > 0)
        page = page.map!((r) {
          auto j = Json.emptyObject;
          j[set.key] = r[set.key];
          foreach (f; q.select)
            if (r[f].type != Json.Type.undefined)
              j[f] = r[f];
          return j;
        }).array;

      auto body = Json.emptyObject;
      body["@odata.context"] = "$metadata#" ~ set.name;
      if (q.count)
        body["@odata.count"] = i64 ? Json(total.to!string) : Json(total);
      body["value"] = Json(page);
      odataHeaders(res, i64);
      res.writeJsonBody(body, 200, res.headers["Content-Type"]);
    });
  }

  private static bool int64AsString(HTTPServerRequest req) {
    return req.headers.get("Accept", "").canFind("IEEE754Compatible=true")
      || req.headers.get("Content-Type", "").canFind("IEEE754Compatible=true");
  }

  private static void odataHeaders(HTTPServerResponse res, bool i64) {
    res.headers["OData-Version"] = "4.0";
    res.headers["Content-Type"] = "application/json;odata.metadata=minimal" ~ (i64 ? ";IEEE754Compatible=true" : "");
  }

  string buildMetadata() {
    auto x = appender!string;
    x ~= `<?xml version="1.0" encoding="utf-8"?>` ~ "\n";
    x ~= `<edmx:Edmx Version="4.0" xmlns:edmx="http://docs.oasis-open.org/odata/ns/edmx">` ~ "\n";
    x ~= `  <edmx:DataServices>` ~ "\n";
    x ~= `    <Schema Namespace="` ~ schemaNamespace ~ `" xmlns="http://docs.oasis-open.org/odata/ns/edm">` ~ "\n";
    foreach (s; sets) {
      x ~= `      <EntityType Name="` ~ s.typeName ~ `">` ~ "\n";
      x ~= `        <Key><PropertyRef Name="` ~ s.key ~ `"/></Key>` ~ "\n";
      foreach (p; s.properties)
        x ~= `        <Property Name="` ~ p.name ~ `" Type="` ~ p.type ~ `"`
          ~ (p.nullable ? "" : ` Nullable="false"`) ~ "/>\n";
      x ~= "      </EntityType>\n";
    }
    x ~= `      <EntityContainer Name="EntityContainer">` ~ "\n";
    foreach (s; sets)
      x ~= `        <EntitySet Name="` ~ s.name ~ `" EntityType="` ~ schemaNamespace ~ "." ~ s.typeName ~ `"/>` ~ "\n";
    x ~= "      </EntityContainer>\n    </Schema>\n  </edmx:DataServices>\n</edmx:Edmx>\n";
    return x.data;
  }
}
