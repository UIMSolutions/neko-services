/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Inputs of the use cases (filled by the REST and web adapters).
module uim.platform.portal.application.dtos.requests;

import uim.platform.portal.domain;

@safe:

struct SiteInput {
  string name;
  string slug;
  string description;
  string defaultLocale = "en";
}

struct RoleInput {
  string name;
  string description;
  Right[] rights;
}

struct UserInput {
  string username;
  string displayName;
  string email;
  /// Empty on update = keep the password.
  string password;
  RoleId[] roleIds;
  string locale = "en";
  bool active = true;
}

struct ProfileInput {
  string displayName;
  string email;
  string locale;
  /// Both empty = keep the password.
  string currentPassword;
  string newPassword;
}

struct FileUpload {
  string name;
  string folder;
  string contentType;
  const(ubyte)[] content;
}

struct FileStorageStats {
  size_t files;
  ulong bytes;
  ulong maxUploadBytes;
}
