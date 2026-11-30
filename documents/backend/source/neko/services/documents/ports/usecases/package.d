/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports: the operations the presentation adapters may invoke.
module neko.services.documents.ports.usecases;

import neko.services.documents.domain;
import neko.services.documents.application.dtos;

@safe:

interface IAuthenticationUseCase {
  TokenResponse login(LoginRequest request);
  TokenResponse refresh(RefreshRequest request);
  /// Revoke the refresh token (and optionally all sessions of the user).
  void logout(const Principal principal, string refreshToken, bool everywhere);
  /// Validate a bearer token and build the principal (throws AuthenticationException).
  Principal authenticate(string bearerToken);
  void changePassword(const Principal principal, ChangePasswordRequest request);
  UserDto currentUser(const Principal principal);
}

interface IUserManagementUseCase {
  UserDto[] list(const Principal principal);
  UserDto get(const Principal principal, string id);
  UserDto create(const Principal principal, CreateUserRequest request);
  UserDto update(const Principal principal, string id, UpdateUserRequest request);
  void remove(const Principal principal, string id);
}

interface IRepositoryUseCase {
  RepositoryView[] list(const Principal principal);
  RepositoryView get(const Principal principal, string id);
  RepositoryView create(const Principal principal, RepositoryInput input);
  RepositoryView update(const Principal principal, string id, RepositoryInput input);
  RepositoryView setStatus(const Principal principal, string id, RepositoryStatus status);
  /// `force` deletes all folders and documents of a non-empty repository.
  void remove(const Principal principal, string id, bool force);
}

interface IFolderUseCase {
  /// Folders of a repository: children of `parentFolderId` ("" = root) or, with `all`, the whole tree.
  FolderView[] list(const Principal principal, string repositoryId, string parentFolderId, bool all);
  FolderView get(const Principal principal, string id);
  FolderView create(const Principal principal, FolderInput input);
  /// Rename / describe (paths of all descendants follow a rename).
  FolderView update(const Principal principal, string id, FolderInput input);
  /// Move below `newParentFolderId` ("" = repository root) of the same repository.
  FolderView move(const Principal principal, string id, string newParentFolderId);
  /// `recursive` deletes all contents of a non-empty folder.
  void remove(const Principal principal, string id, bool recursive);
  /// Contents of a folder ("" = repository root) incl. breadcrumbs.
  BrowseView browse(const Principal principal, string repositoryId, string folderId);
}

interface IDocumentUseCase {
  Page!DocumentView search(const Principal principal, DocumentQuery query);
  DocumentView get(const Principal principal, string id);
  DocumentView create(const Principal principal, DocumentInput input);
  DocumentView update(const Principal principal, string id, DocumentInput input);
  /// Move to another folder ("" = root), optionally of another repository.
  DocumentView move(const Principal principal, string id, string repositoryId, string folderId);
  DocumentView archive(const Principal principal, string id);
  DocumentView unarchive(const Principal principal, string id);
  void remove(const Principal principal, string id);
}

interface IVersionUseCase {
  /// New document from an upload (request.documentId empty) or a new version of it.
  DocumentView upload(const Principal principal, UploadRequest request);
  DocumentView checkOut(const Principal principal, string documentId);
  /// Release the lock; a non-empty request.data is stored as a new version first.
  DocumentView checkIn(const Principal principal, UploadRequest request);
  DocumentView cancelCheckOut(const Principal principal, string documentId);
  VersionView[] list(const Principal principal, string documentId);
  /// All versions of all readable documents (OData).
  VersionView[] listAll(const Principal principal);
  /// Content of a version ("" = current).
  ContentDownload download(const Principal principal, string documentId, string versionId);
  /// Make an old version current again (as a new version).
  DocumentView restore(const Principal principal, string documentId, string versionId, string comment);
}

interface IShareUseCase {
  /// Shares of a document, or ("" ) all shares the caller may manage.
  ShareView[] list(const Principal principal, string documentId);
  CreatedShare create(const Principal principal, ShareInput input);
  ShareView revoke(const Principal principal, string id);
  void remove(const Principal principal, string id);

  // ── anonymous access through a link token ──
  PublicShareView resolve(string token);
  ContentDownload downloadShared(string token);
}

interface IPermissionUseCase {
  /// Grants on a resource ("" type/id: all grants the caller may manage).
  PermissionView[] list(const Principal principal, string resourceType, string resourceId);
  /// Insert or update the grant of a user on a resource.
  PermissionView grant(const Principal principal, PermissionInput input);
  void revoke(const Principal principal, string id);
  /// Effective level of the caller on a resource.
  EffectivePermission effective(const Principal principal, string resourceType, string resourceId);
}

interface IFavoriteUseCase {
  FavoriteView[] list(const Principal principal);
  FavoriteView add(const Principal principal, string resourceType, string resourceId);
  void remove(const Principal principal, string id);
}

interface IDashboardUseCase {
  DashboardDto summary(const Principal principal);
}

interface IMaintenanceUseCase {
  /// Expire shares, purge old refresh tokens (all tenants).
  MaintenanceReport run();
}
