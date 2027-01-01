/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.dtos.access;

import neko.service;
import neko.services.auditlog.domain;

@safe:

struct LoginRequest {
  string tenant;
  string userName;
  string password;
  string ipAddress;
  string userAgent;
}

struct LoginResult {
  string token;
  long expiresAt; /// stdTime
  Caller caller;
}

/// A user without the password hash.
struct UserInfo {
  string id;
  string userName;
  string displayName;
  string email;
  string[] roles;
  string language;
  bool active;
}

/// An empty password keeps the current one on update.
struct SaveUserRequest {
  string userName;
  string displayName;
  string email;
  string password;
  string[] roles;
  string language;
  bool active = true;
}

struct RoleInfo {
  string name;
  string description;
  string[] permissions;
  bool builtin;
}

struct TenantInfo {
  string id;
  string name;
  bool active;
}

struct CreateTenantRequest {
  string id;
  string name;
  string adminUser;
  string adminPassword;
}
