/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports: what the presentation adapters may ask the application to do.
module uim.platform.portal.ports.usecases;

import uim.platform.portal.domain;
import uim.platform.portal.application.dtos;

@safe:

interface IAuthenticate {
  /// Check the credentials; throws UnauthorizedException.
  Principal login(string username, string password);
  /// Rebuild the principal of a session or token (rights may have changed); throws UnauthorizedException.
  Principal principalOf(UserId id);
}

interface IManageSites {
  Site[] list(in Principal who);
  Site get(in Principal who, SiteId id);
  Site create(in Principal who, SiteInput input);
  Site update(in Principal who, SiteId id, SiteInput input);
  Site publish(in Principal who, SiteId id);
  Site unpublish(in Principal who, SiteId id);
  void remove(in Principal who, SiteId id);
}

interface IManageRoles {
  Role[] list(in Principal who);
  Role get(in Principal who, RoleId id);
  Role create(in Principal who, RoleInput input);
  Role update(in Principal who, RoleId id, RoleInput input);
  void remove(in Principal who, RoleId id);
}

interface IManageUsers {
  User[] list(in Principal who);
  User get(in Principal who, UserId id);
  User create(in Principal who, UserInput input);
  User update(in Principal who, UserId id, UserInput input);
  void remove(in Principal who, UserId id);
  /// The signed-in user changes their own profile (no right needed).
  User updateProfile(in Principal who, ProfileInput input);
}

interface IManageFiles {
  StoredFile[] list(in Principal who, string folder = null);
  StoredFile get(in Principal who, FileId id);
  StoredFile upload(in Principal who, FileUpload upload);
  /// Metadata and content.
  StoredFile download(in Principal who, FileId id, out ubyte[] content);
  void remove(in Principal who, FileId id);
  FileStorageStats stats(in Principal who);
}
