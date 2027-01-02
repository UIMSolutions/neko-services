/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Request and response models of the document management use cases.
///
/// Inputs contain only client-changeable fields; views add computed fields
/// (caller's permission, counts, paths) and never expose secrets or storage keys.
module neko.services.documents.application.dtos.content;

import neko.services.documents.domain;

@safe:

// ── repositories ────────────────────────────────────────────────────────────

struct RepositoryInput {
  string name;
  string description;
  long maxFileSize = 104_857_600;
  string[] allowedFileTypes;
}

struct RepositoryView {
  string id;
  string tenantId;
  string name;
  string description;
  string status;
  long maxFileSize;
  string[] allowedFileTypes;
  long createdAt;
  long updatedAt;
  string createdBy;
  size_t folderCount;
  size_t documentCount;
  long storageBytes;
  /// effective permission of the caller
  string myPermission;

  static RepositoryView from(const ref Repository r, PermissionLevel level) {
    RepositoryView v;
    v.id = r.id.value;
    v.tenantId = r.tenantId.value;
    v.name = r.name;
    v.description = r.description;
    v.status = cast(string) r.status;
    v.maxFileSize = r.maxFileSize;
    v.allowedFileTypes = r.allowedFileTypes.dup;
    v.createdAt = r.createdAt;
    v.updatedAt = r.updatedAt;
    v.createdBy = r.createdBy.value;
    v.myPermission = cast(string) level;
    return v;
  }
}

// ── folders ─────────────────────────────────────────────────────────────────

struct FolderInput {
  string repositoryId;
  /// "" = repository root
  string parentFolderId;
  string name;
  string description;
}

struct FolderView {
  string id;
  string repositoryId;
  string parentFolderId;
  string name;
  string description;
  string path;
  long createdAt;
  long updatedAt;
  string createdBy;
  string myPermission;

  static FolderView from(const ref Folder f, PermissionLevel level) {
    FolderView v;
    v.id = f.id.value;
    v.repositoryId = f.repositoryId.value;
    v.parentFolderId = f.parentFolderId.value;
    v.name = f.name;
    v.description = f.description;
    v.path = f.path;
    v.createdAt = f.createdAt;
    v.updatedAt = f.updatedAt;
    v.createdBy = f.createdBy.value;
    v.myPermission = cast(string) level;
    return v;
  }
}

/// Contents of one folder (or of the repository root).
struct BrowseView {
  RepositoryView repository;
  /// empty id = repository root
  FolderView folder;
  /// root → … → parent of `folder`
  FolderView[] breadcrumbs;
  FolderView[] folders;
  DocumentView[] documents;
  string myPermission;
}

// ── documents ───────────────────────────────────────────────────────────────

struct DocumentInput {
  string repositoryId;
  /// "" = repository root
  string folderId;
  string name;
  string description;
  ContentCategory contentCategory = ContentCategory.file;
  string linkUrl;
  string[] tags;
  string[string] properties;
}

struct DocumentView {
  string id;
  string tenantId;
  string repositoryId;
  string folderId;
  string name;
  string description;
  string contentCategory;
  string linkUrl;
  string status;
  string[] tags;
  string[string] properties;
  string currentVersionId;
  string versionLabel;
  int versionCount;
  string mimeType;
  long fileSize;
  string checksum;
  string checkedOutBy;
  string checkedOutByName;
  long checkedOutAt;
  bool checkedOutByMe;
  long createdAt;
  long updatedAt;
  string createdBy;
  string updatedBy;
  /// folder path + name, e.g. "/Contracts/2026/offer.pdf"
  string path;
  bool isFavorite;
  string myPermission;

  static DocumentView from(const ref Document d, string folderPath, PermissionLevel level, UserId caller) {
    DocumentView v;
    v.id = d.id.value;
    v.tenantId = d.tenantId.value;
    v.repositoryId = d.repositoryId.value;
    v.folderId = d.folderId.value;
    v.name = d.name;
    v.description = d.description;
    v.contentCategory = cast(string) d.contentCategory;
    v.linkUrl = d.linkUrl;
    v.status = cast(string) d.status;
    v.tags = d.tags.dup;
    foreach (k, val; d.properties)
      v.properties[k] = val;
    v.currentVersionId = d.currentVersionId.value;
    v.versionLabel = d.versionLabel;
    v.versionCount = d.versionCount;
    v.mimeType = d.mimeType;
    v.fileSize = d.fileSize;
    v.checksum = d.checksum;
    v.checkedOutBy = d.checkedOutBy.value;
    v.checkedOutByName = d.checkedOutByName;
    v.checkedOutAt = d.checkedOutAt;
    v.checkedOutByMe = d.isCheckedOut && d.checkedOutBy == caller;
    v.createdAt = d.createdAt;
    v.updatedAt = d.updatedAt;
    v.createdBy = d.createdBy.value;
    v.updatedBy = d.updatedBy.value;
    v.path = childPath(folderPath, d.name);
    v.myPermission = cast(string) level;
    return v;
  }
}

// ── versions & content ──────────────────────────────────────────────────────

struct UploadRequest {
  /// existing document (new version) or "" (create a document from the upload)
  string documentId;
  /// for a new document
  string repositoryId;
  string folderId;
  string description;
  /// client file name (only the last path segment is used)
  string fileName;
  string mimeType;
  const(ubyte)[] data;
  bool majorVersion;
  string comment;
}

struct VersionView {
  string id;
  string documentId;
  string label;
  int major;
  int minor;
  string status;
  string fileName;
  string mimeType;
  long fileSize;
  string checksum;
  string comment;
  long createdAt;
  string createdBy;
  string createdByName;

  static VersionView from(const ref DocumentVersion v) {
    VersionView r;
    r.id = v.id.value;
    r.documentId = v.documentId.value;
    r.label = v.label;
    r.major = v.major;
    r.minor = v.minor;
    r.status = cast(string) v.status;
    r.fileName = v.fileName;
    r.mimeType = v.mimeType;
    r.fileSize = v.fileSize;
    r.checksum = v.checksum;
    r.comment = v.comment;
    r.createdAt = v.createdAt;
    r.createdBy = v.createdBy.value;
    r.createdByName = v.createdByName;
    return r;
  }
}

struct ContentDownload {
  string fileName;
  string mimeType;
  long size;
  string checksum;
  string versionLabel;
  immutable(ubyte)[] data;
}

// ── shares ──────────────────────────────────────────────────────────────────

struct ShareInput {
  string documentId;
  ShareType shareType = ShareType.internal;
  string sharedWith;
  PermissionLevel permissionLevel = PermissionLevel.read;
  /// epoch millis, 0 = none (internal) / service maximum (links)
  long expiresAt;
  string note;
}

struct ShareView {
  string id;
  string documentId;
  string documentName;
  string shareType;
  string sharedWith;
  string permissionLevel;
  /// effective status (active shares past their expiry are "expired")
  string status;
  long expiresAt;
  string note;
  long accessCount;
  long lastAccessedAt;
  long createdAt;
  string createdBy;

  static ShareView from(const ref Share s, string documentName, long now) {
    ShareView v;
    v.id = s.id.value;
    v.documentId = s.documentId.value;
    v.documentName = documentName;
    v.shareType = cast(string) s.shareType;
    v.sharedWith = s.sharedWith;
    v.permissionLevel = cast(string) s.permissionLevel;
    v.status = cast(string) s.effectiveStatus(now);
    v.expiresAt = s.expiresAt;
    v.note = s.note;
    v.accessCount = s.accessCount;
    v.lastAccessedAt = s.lastAccessedAt;
    v.createdAt = s.createdAt;
    v.createdBy = s.createdBy.value;
    return v;
  }
}

/// Result of creating a share: the link token is returned exactly once.
struct CreatedShare {
  ShareView share;
  /// link shares only
  string token;
}

/// What an anonymous link recipient may see.
struct PublicShareView {
  string documentName;
  string fileName;
  string mimeType;
  long fileSize;
  string versionLabel;
  long expiresAt;
  string note;
}

// ── permissions ─────────────────────────────────────────────────────────────

struct PermissionInput {
  ResourceType resourceType = ResourceType.document;
  string resourceId;
  string userName;
  PermissionLevel level = PermissionLevel.read;
}

struct PermissionView {
  string id;
  string resourceType;
  string resourceId;
  string resourceName;
  string userName;
  string level;
  long createdAt;
  long updatedAt;
  string createdBy;

  static PermissionView from(const ref Permission p, string resourceName) {
    PermissionView v;
    v.id = p.id.value;
    v.resourceType = cast(string) p.resourceType;
    v.resourceId = p.resourceId;
    v.resourceName = resourceName;
    v.userName = p.userName;
    v.level = cast(string) p.level;
    v.createdAt = p.createdAt;
    v.updatedAt = p.updatedAt;
    v.createdBy = p.createdBy.value;
    return v;
  }
}

struct EffectivePermission {
  string resourceType;
  string resourceId;
  string level;
  bool canRead;
  bool canWrite;
  bool canAdmin;
}

// ── favorites ───────────────────────────────────────────────────────────────

struct FavoriteView {
  string id;
  string resourceType;
  string resourceId;
  string repositoryId;
  string name;
  string path;
  long createdAt;
}

// ── dashboard & maintenance ─────────────────────────────────────────────────

struct StatusCount {
  string status;
  size_t count;
}

struct DashboardDto {
  size_t repositories;
  size_t folders;
  size_t documents;
  size_t versions;
  long storageBytes;
  size_t checkedOut;
  size_t checkedOutByMe;
  size_t activeShares;
  size_t favorites;
  StatusCount[] documentsByStatus;
  DocumentView[] recentDocuments;
  DocumentView[] myCheckouts;
}

struct MaintenanceReport {
  size_t sharesExpired;
  size_t tokensRemoved;
}
