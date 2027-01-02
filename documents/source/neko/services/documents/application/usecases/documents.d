/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Document metadata: search, create, update, move, archive, delete.
module neko.services.documents.application.usecases.documents;

import std.algorithm : canFind, sort;
import std.array : array;
import std.string : indexOf, strip, toLower;
import std.uni : icmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

class DocumentService : IDocumentUseCase {
  private Stores s;
  private AccessService access;
  private CascadeService cascade;

  this(Stores stores, AccessService access, CascadeService cascade) {
    s = stores;
    this.access = access;
    this.cascade = cascade;
  }

  Page!DocumentView search(const Principal principal, DocumentQuery q) {
    auto ctx = access.context(principal);
    auto text = q.text.strip.toLower;
    auto tag = q.tag.strip.toLower;
    if (q.status.length > 0 && !isMember!DocumentStatus(q.status))
      throw new ValidationException("status must be one of: draft, active, checkedOut, archived");

    Document[] hits;
    foreach (d; s.documents.findAll(ctx.tenant)) {
      if (q.repositoryId.length > 0 && d.repositoryId.value != q.repositoryId)
        continue;
      if (q.folderId == "root") {
        if (!d.folderId.isEmpty)
          continue;
      } else if (q.folderId.length > 0 && d.folderId.value != q.folderId) {
        if (!q.recursive || !isBelow(ctx, d.folderId, FolderId(q.folderId)))
          continue;
      }
      if (q.status.length > 0 && cast(string) d.status != q.status)
        continue;
      if (!q.includeArchived && q.status.length == 0 && d.status == DocumentStatus.archived && text.length == 0 && tag.length == 0)
        continue; // archived documents only show up when asked for or searched
      if (q.checkedOutBy.length > 0 && d.checkedOutBy.value != q.checkedOutBy)
        continue;
      if (tag.length > 0 && !d.tags.canFind!((t) => t.toLower == tag))
        continue;
      if (text.length > 0 && d.name.toLower.indexOf(text) < 0 && d.description.toLower.indexOf(text) < 0
          && !d.tags.canFind!((t) => t.toLower.indexOf(text) >= 0))
        continue;
      if (!satisfies(ctx.ofDocument(d), PermissionLevel.read))
        continue;
      hits ~= d;
    }

    auto key = q.orderBy.length > 0 && q.orderBy[0] == '-' ? q.orderBy[1 .. $] : q.orderBy;
    bool desc = q.orderBy.length > 0 && q.orderBy[0] == '-';
    bool less(const ref Document a, const ref Document b) {
      switch (key) {
      case "updatedAt": return a.updatedAt < b.updatedAt;
      case "createdAt": return a.createdAt < b.createdAt;
      case "fileSize": return a.fileSize < b.fileSize;
      default: return icmp(a.name, b.name) < 0;
      }
    }

    if (desc)
      hits.sort!((a, b) => less(b, a));
    else
      hits.sort!((a, b) => less(a, b));

    Page!DocumentView page;
    page.total = hits.length;
    auto limit = q.limit == 0 ? size_t.max : q.limit;
    foreach (i, d; hits) {
      if (i < q.offset)
        continue;
      if (page.items.length >= limit)
        break;
      page.items ~= documentView(ctx, d, s);
    }
    return page;
  }

  DocumentView get(const Principal principal, string id) {
    auto ctx = access.context(principal);
    auto d = ctx.document(id);
    return documentView(ctx, d, s);
  }

  DocumentView create(const Principal principal, DocumentInput input) {
    auto ctx = access.context(principal);
    auto repo = ctx.repository(input.repositoryId);
    AccessContext.demandWritable(repo);
    if (input.folderId.length > 0) {
      auto f = ctx.folder(input.folderId);
      if (f.repositoryId != repo.id)
        throw new ValidationException("Folder belongs to another repository");
    }
    AccessContext.demand(ctx.ofContainer(repo, input.folderId), PermissionLevel.write, "create documents here");

    auto now = nowMillis();
    Document d;
    d.id = DocumentId(newId());
    d.tenantId = ctx.tenant;
    d.repositoryId = repo.id;
    d.folderId = FolderId(input.folderId);
    d.createdBy = ctx.user;
    d.updatedBy = ctx.user;
    d.createdAt = now;
    d.updatedAt = now;
    d.status = DocumentStatus.draft;
    d.contentCategory = input.contentCategory;
    apply(d, input);
    if (d.contentCategory != ContentCategory.file)
      d.status = DocumentStatus.active; // links / references have no content to wait for
    ensureValid(d);
    ensureNameFree(s, ctx.tenant, d.repositoryId, d.folderId, d.name);
    s.documents.save(d);
    return documentView(ctx, d, s);
  }

  DocumentView update(const Principal principal, string id, DocumentInput input) {
    auto ctx = access.context(principal);
    auto d = ctx.document(id);
    auto repo = ctx.repository(d.repositoryId.value);
    AccessContext.demandWritable(repo);
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.write, "change the document");
    demandUnlocked(ctx, d);
    if (d.status == DocumentStatus.archived)
      throw new ConflictException("Archived documents are read only (unarchive first)");
    if (input.contentCategory != d.contentCategory && d.hasContent)
      throw new ValidationException("contentCategory cannot change once content was uploaded");

    auto oldName = d.name;
    d.contentCategory = input.contentCategory;
    apply(d, input);
    ensureValid(d);
    if (oldName != d.name)
      ensureNameFree(s, ctx.tenant, d.repositoryId, d.folderId, d.name, d.id.value);
    d.updatedAt = nowMillis();
    d.updatedBy = ctx.user;
    s.documents.save(d);
    return documentView(ctx, d, s);
  }

  DocumentView move(const Principal principal, string id, string repositoryId, string folderId) {
    auto ctx = access.context(principal);
    auto d = ctx.document(id);
    auto source = ctx.repository(d.repositoryId.value);
    AccessContext.demandWritable(source);
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.write, "move the document");
    demandUnlocked(ctx, d);

    auto target = repositoryId.length > 0 ? ctx.repository(repositoryId) : source;
    AccessContext.demandWritable(target);
    if (folderId.length > 0) {
      auto f = ctx.folder(folderId);
      if (f.repositoryId != target.id)
        throw new ValidationException("Target folder belongs to another repository");
    }
    AccessContext.demand(ctx.ofContainer(target, folderId), PermissionLevel.write, "move documents into the target");
    if (target.id == d.repositoryId && folderId == d.folderId.value)
      return documentView(ctx, d, s);
    if (target.id != source.id) {
      // the target's upload policy applies to the existing content as well
      if (d.hasContent && !target.allowsExtension(fileExtension(d.name)))
        throw new ValidationException("Repository '" ~ target.name ~ "' does not accept ." ~ fileExtension(d.name) ~ " files");
      if (d.hasContent && target.maxFileSize > 0)
        foreach (v; s.versions.findAll(ctx.tenant))
          if (v.documentId == d.id && v.fileSize > target.maxFileSize)
            throw new ValidationException("Version " ~ v.label ~ " exceeds the maximum file size of the target repository");
    }
    ensureNameFree(s, ctx.tenant, target.id, FolderId(folderId), d.name, d.id.value);
    d.repositoryId = target.id;
    d.folderId = FolderId(folderId);
    d.updatedAt = nowMillis();
    d.updatedBy = ctx.user;
    s.documents.save(d);
    return documentView(ctx, d, s);
  }

  DocumentView archive(const Principal principal, string id) {
    return setArchived(principal, id, true);
  }

  DocumentView unarchive(const Principal principal, string id) {
    return setArchived(principal, id, false);
  }

  void remove(const Principal principal, string id) {
    auto ctx = access.context(principal);
    auto d = ctx.document(id);
    AccessContext.demandWritable(ctx.repository(d.repositoryId.value));
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.admin, "delete the document");
    demandUnlocked(ctx, d);
    cascade.removeDocument(d);
  }

  private DocumentView setArchived(const Principal principal, string id, bool archived) {
    auto ctx = access.context(principal);
    auto d = ctx.document(id);
    AccessContext.demandWritable(ctx.repository(d.repositoryId.value));
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.write, archived ? "archive the document" : "unarchive the document");
    if (archived) {
      if (d.isCheckedOut)
        throw new ConflictException("A checked out document cannot be archived");
      d.status = DocumentStatus.archived;
    } else {
      if (d.status != DocumentStatus.archived)
        return documentView(ctx, d, s);
      d.status = d.hasContent || d.contentCategory != ContentCategory.file ? DocumentStatus.active : DocumentStatus.draft;
    }
    d.updatedAt = nowMillis();
    d.updatedBy = ctx.user;
    s.documents.save(d);
    return documentView(ctx, d, s);
  }

  private static void apply(ref Document d, const ref DocumentInput input) {
    d.name = input.name.strip;
    d.description = input.description.strip;
    d.linkUrl = d.contentCategory == ContentCategory.file ? "" : input.linkUrl.strip;
    d.tags = cleanTags(input.tags);
    string[string] props;
    foreach (k, v; input.properties)
      if (k.strip.length > 0)
        props[k.strip] = v;
    d.properties = props;
  }

  private static void demandUnlocked(AccessContext ctx, const ref Document d) {
    if (d.isLockedFor(ctx.user))
      throw new ConflictException("Document is checked out by " ~ d.checkedOutByName);
  }

  private bool isBelow(AccessContext ctx, FolderId candidate, FolderId root) {
    if (candidate.isEmpty)
      return false;
    if (candidate == root)
      return true;
    Folder f;
    return ctx.tryFolder(candidate.value, f) && ctx.ancestorsOf(f).canFind(root);
  }
}
