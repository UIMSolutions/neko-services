/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Content and versioning: upload, check-out / check-in, download, restore.
module neko.services.documents.application.usecases.versions;

import std.algorithm : sort;
import std.conv : to;
import std.string : strip;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

class VersionService : IVersionUseCase {
  private Stores s;
  private AccessService access;
  /// service-wide upload limit in bytes
  private long maxUploadBytes;

  this(Stores stores, AccessService access, long maxUploadBytes) {
    s = stores;
    this.access = access;
    this.maxUploadBytes = maxUploadBytes;
  }

  DocumentView upload(const Principal principal, UploadRequest r) {
    auto ctx = access.context(principal);
    auto fileName = baseFileName(r.fileName);
    Document d;
    if (r.documentId.length == 0) {
      // create the document from the upload
      if (fileName.length == 0)
        throw new ValidationException("fileName is required");
      auto repo = ctx.repository(r.repositoryId);
      AccessContext.demandWritable(repo);
      if (r.folderId.length > 0 && ctx.folder(r.folderId).repositoryId != repo.id)
        throw new ValidationException("Folder belongs to another repository");
      AccessContext.demand(ctx.ofContainer(repo, r.folderId), PermissionLevel.write, "upload documents here");
      checkPolicy(repo, fileName, r.data.length);

      auto now = nowMillis();
      d.id = DocumentId(newId());
      d.tenantId = ctx.tenant;
      d.repositoryId = repo.id;
      d.folderId = FolderId(r.folderId);
      d.name = fileName;
      d.description = r.description.strip;
      d.createdBy = ctx.user;
      d.createdAt = now;
      ensureValid(d);
      ensureNameFree(s, ctx.tenant, d.repositoryId, d.folderId, d.name);
      addVersion(ctx, d, r, fileName);
      return documentView(ctx, d, s);
    }

    d = ctx.document(r.documentId);
    auto repo = ctx.repository(d.repositoryId.value);
    prepareNewVersion(ctx, repo, d);
    if (fileName.length == 0)
      fileName = d.name;
    checkPolicy(repo, fileName, r.data.length);
    addVersion(ctx, d, r, fileName);
    return documentView(ctx, d, s);
  }

  DocumentView checkOut(const Principal principal, string documentId) {
    auto ctx = access.context(principal);
    auto d = ctx.document(documentId);
    AccessContext.demandWritable(ctx.repository(d.repositoryId.value));
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.write, "check out the document");
    if (d.contentCategory != ContentCategory.file)
      throw new ValidationException("Only file documents can be checked out");
    if (d.status == DocumentStatus.archived)
      throw new ConflictException("Archived documents cannot be checked out");
    if (d.isCheckedOut)
      throw new ConflictException(d.checkedOutBy == ctx.user ? "You have already checked out this document"
          : "Document is already checked out by " ~ d.checkedOutByName);
    d.checkedOutBy = ctx.user;
    d.checkedOutByName = ctx.userName;
    d.checkedOutAt = nowMillis();
    d.status = DocumentStatus.checkedOut;
    d.updatedAt = d.checkedOutAt;
    d.updatedBy = ctx.user;
    s.documents.save(d);
    return documentView(ctx, d, s);
  }

  DocumentView checkIn(const Principal principal, UploadRequest r) {
    auto ctx = access.context(principal);
    auto d = ctx.document(r.documentId);
    auto repo = ctx.repository(d.repositoryId.value);
    if (!d.isCheckedOut)
      throw new ConflictException("Document is not checked out");
    if (d.checkedOutBy != ctx.user)
      throw new ConflictException("Document is checked out by " ~ d.checkedOutByName);
    if (r.data.length > 0) {
      prepareNewVersion(ctx, repo, d);
      auto fileName = baseFileName(r.fileName).length > 0 ? baseFileName(r.fileName) : d.name;
      checkPolicy(repo, fileName, r.data.length);
      addVersion(ctx, d, r, fileName);
    }
    release(ctx, d);
    return documentView(ctx, d, s);
  }

  DocumentView cancelCheckOut(const Principal principal, string documentId) {
    auto ctx = access.context(principal);
    auto d = ctx.document(documentId);
    if (!d.isCheckedOut)
      throw new ConflictException("Document is not checked out");
    if (d.checkedOutBy != ctx.user)
      AccessContext.demand(ctx.ofDocument(d), PermissionLevel.admin, "cancel the check-out of another user");
    release(ctx, d);
    return documentView(ctx, d, s);
  }

  VersionView[] list(const Principal principal, string documentId) {
    auto ctx = access.context(principal);
    auto d = ctx.document(documentId);
    VersionView[] views;
    foreach (v; s.versions.findAll(ctx.tenant))
      if (v.documentId == d.id)
        views ~= VersionView.from(v);
    views.sort!((a, b) => a.major > b.major || (a.major == b.major && a.minor > b.minor));
    return views;
  }

  VersionView[] listAll(const Principal principal) {
    auto ctx = access.context(principal);
    bool[string] readable;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (satisfies(ctx.ofDocument(d), PermissionLevel.read))
        readable[d.id.value] = true;
    VersionView[] views;
    foreach (v; s.versions.findAll(ctx.tenant))
      if (v.documentId.value in readable)
        views ~= VersionView.from(v);
    return views;
  }

  ContentDownload download(const Principal principal, string documentId, string versionId) {
    auto ctx = access.context(principal);
    auto d = ctx.document(documentId);
    return loadContent(s, ctx.tenant, d, versionId.length > 0 ? versionId : d.currentVersionId.value);
  }

  DocumentView restore(const Principal principal, string documentId, string versionId, string comment) {
    auto ctx = access.context(principal);
    auto d = ctx.document(documentId);
    auto repo = ctx.repository(d.repositoryId.value);
    prepareNewVersion(ctx, repo, d);
    DocumentVersion old;
    if (!s.versions.tryFind(ctx.tenant, versionId, old) || old.documentId != d.id)
      throw new NotFoundException("Version", versionId);
    if (old.id == d.currentVersionId)
      throw new ConflictException("Version " ~ old.label ~ " is already the current version");
    auto content = loadContent(s, ctx.tenant, d, versionId);
    UploadRequest r;
    r.data = content.data;
    r.mimeType = old.mimeType;
    r.comment = comment.strip.length > 0 ? comment.strip : "Restored from version " ~ old.label;
    addVersion(ctx, d, r, old.fileName, true);
    return documentView(ctx, d, s);
  }

  // ── helpers ─────────────────────────────────────────────────────────────

  /// Authorization and state checks before a new version is added.
  private void prepareNewVersion(AccessContext ctx, const ref Repository repo, const ref Document d) {
    AccessContext.demandWritable(repo);
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.write, "upload a new version");
    if (d.contentCategory != ContentCategory.file)
      throw new ValidationException("Only file documents have content");
    if (d.status == DocumentStatus.archived)
      throw new ConflictException("Archived documents are read only (unarchive first)");
    if (d.isLockedFor(ctx.user))
      throw new ConflictException("Document is checked out by " ~ d.checkedOutByName);
  }

  private void checkPolicy(const ref Repository repo, string fileName, size_t size) {
    if (size == 0)
      throw new ValidationException("The uploaded content is empty");
    auto limit = repo.maxFileSize > 0 && repo.maxFileSize < maxUploadBytes ? repo.maxFileSize : maxUploadBytes;
    if (cast(long) size > limit)
      throw new ValidationException("File exceeds the maximum size of " ~ limit.to!string ~ " bytes");
    auto ext = fileExtension(fileName);
    if (!repo.allowsExtension(ext))
      throw new ValidationException("Repository '" ~ repo.name ~ "' does not accept "
          ~ (ext.length > 0 ? "." ~ ext : "files without extension") ~ " (allowed: " ~ joinList(repo.allowedFileTypes) ~ ")");
  }

  /// Store the content as the next version of `d` and save both.
  /// Identical content (same checksum as the current version) creates no new version.
  private void addVersion(AccessContext ctx, ref Document d, const ref UploadRequest r, string fileName, bool force = false) {
    auto now = nowMillis();
    auto versionId = DocumentVersionId(newId());
    auto key = contentKey(ctx.tenant, d.id, versionId);
    auto info = s.content.put(key, r.data);
    if (!force && d.hasContent && info.checksum == d.checksum) {
      s.content.remove(key);
      return;
    }

    auto number = d.versionNumber.next(r.majorVersion);
    foreach (v; s.versions.findAll(ctx.tenant))
      if (v.documentId == d.id && v.status == VersionStatus.current) {
        v.status = VersionStatus.superseded;
        s.versions.save(v);
      }

    DocumentVersion ver;
    ver.id = versionId;
    ver.tenantId = ctx.tenant;
    ver.documentId = d.id;
    ver.major = number.major;
    ver.minor = number.minor;
    ver.label = number.label;
    ver.status = VersionStatus.current;
    ver.fileName = fileName;
    ver.mimeType = r.mimeType.strip.length > 0 && r.mimeType != "application/octet-stream"
      ? r.mimeType.strip : mimeTypeFor(fileExtension(fileName));
    ver.fileSize = info.size;
    ver.checksum = info.checksum;
    ver.comment = r.comment.strip.length > 0 ? r.comment.strip : (d.hasContent ? "" : "Initial version");
    ver.contentKey = key;
    ver.createdBy = ctx.user;
    ver.createdByName = ctx.userName;
    ver.createdAt = now;
    ver.updatedAt = now;
    s.versions.save(ver);

    d.currentVersionId = ver.id;
    d.versionLabel = ver.label;
    d.versionMajor = ver.major;
    d.versionMinor = ver.minor;
    d.versionCount++;
    d.mimeType = ver.mimeType;
    d.fileSize = ver.fileSize;
    d.checksum = ver.checksum;
    if (d.status == DocumentStatus.draft)
      d.status = DocumentStatus.active;
    d.updatedAt = now;
    d.updatedBy = ctx.user;
    s.documents.save(d);
  }

  private void release(AccessContext ctx, ref Document d) {
    d.checkedOutBy = UserId.init;
    d.checkedOutByName = "";
    d.checkedOutAt = 0;
    d.status = d.hasContent ? DocumentStatus.active : DocumentStatus.draft;
    d.updatedAt = nowMillis();
    d.updatedBy = ctx.user;
    s.documents.save(d);
  }

  private static string joinList(const string[] values) {
    import std.array : join;

    return values.join(", ");
  }
}

/// Storage key of a version's content.
string contentKey(TenantId tenant, DocumentId document, DocumentVersionId ver) pure {
  return tenant.value ~ "/" ~ document.value ~ "/" ~ ver.value;
}
