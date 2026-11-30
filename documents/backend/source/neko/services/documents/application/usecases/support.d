/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Helpers shared by the document management use cases.
module neko.services.documents.application.usecases.support;

import std.algorithm : sort;
import std.array : array;
import std.string : strip;
import std.uni : icmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;

@safe:

/// Names are unique (ignoring case) among the folders and documents of one container.
void ensureNameFree(Stores s, TenantId tenant, RepositoryId repository, FolderId container, string name,
    string excludeId = "") {
  foreach (f; s.folders.findAll(tenant))
    if (f.repositoryId == repository && f.parentFolderId == container && f.id.value != excludeId && sameName(f.name, name))
      throw new ConflictException("A folder named '" ~ f.name ~ "' already exists here");
  foreach (d; s.documents.findAll(tenant))
    if (d.repositoryId == repository && d.folderId == container && d.id.value != excludeId && sameName(d.name, name))
      throw new ConflictException("A document named '" ~ d.name ~ "' already exists here");
}

/// Trimmed, de-duplicated tags.
string[] cleanTags(const string[] raw) {
  import std.algorithm : canFind;

  string[] tags;
  foreach (t; raw) {
    auto v = t.strip;
    if (v.length > 0 && !tags.canFind(v))
      tags ~= v;
  }
  return tags;
}

FolderView[] sortedFolders(FolderView[] list) {
  list.sort!((a, b) => icmp(a.name, b.name) < 0);
  return list;
}

DocumentView[] sortedDocuments(DocumentView[] list) {
  list.sort!((a, b) => icmp(a.name, b.name) < 0);
  return list;
}

DocumentView documentView(AccessContext ctx, const ref Document d, Stores s) {
  auto view = DocumentView.from(d, ctx.folderPath(d.folderId), ctx.ofDocument(d), ctx.user);
  view.isFavorite = isFavorite(s, ctx, ResourceType.document, d.id.value);
  return view;
}

bool isFavorite(Stores s, AccessContext ctx, ResourceType type, string id) {
  foreach (f; s.favorites.findAll(ctx.tenant))
    if (f.userId == ctx.user && f.resourceType == type && f.resourceId == id)
      return true;
  return false;
}

/// Content of version `versionId` of `d` (404 if missing).
ContentDownload loadContent(Stores s, TenantId tenant, const ref Document d, string versionId) {
  if (versionId.length == 0)
    throw new NotFoundException("Content of document", d.name);
  DocumentVersion v;
  if (!s.versions.tryFind(tenant, versionId, v) || v.documentId != d.id)
    throw new NotFoundException("Version", versionId);
  ContentDownload c;
  if (!s.content.get(v.contentKey, c.data))
    throw new NotFoundException("Content of version", v.label);
  c.fileName = v.id == d.currentVersionId ? d.name : v.fileName;
  c.mimeType = v.mimeType;
  c.size = v.fileSize;
  c.checksum = v.checksum;
  c.versionLabel = v.label;
  return c;
}
