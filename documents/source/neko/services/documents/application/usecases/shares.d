/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Sharing: internal shares (permission grants for tenant users) and
/// read-only, expiring link shares (external / public) with random tokens.
module neko.services.documents.application.usecases.shares;

import std.algorithm : sort;
import std.conv : to;
import std.string : strip, toLower;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

struct ShareSettings {
  /// allow external / public link shares
  bool linksEnabled = true;
  /// maximum (and default) lifetime of a link share in days
  int maxLinkDays = 30;
}

class ShareService : IShareUseCase {
  private Stores s;
  private AccessService access;
  private ISecretGenerator secrets;
  private ShareSettings settings;

  this(Stores stores, AccessService access, ISecretGenerator secrets, ShareSettings settings) {
    s = stores;
    this.access = access;
    this.secrets = secrets;
    this.settings = settings;
  }

  ShareView[] list(const Principal principal, string documentId) {
    auto ctx = access.context(principal);
    auto now = nowMillis();
    ShareView[] views;
    if (documentId.length > 0) {
      auto d = ctx.document(documentId);
      AccessContext.demand(ctx.ofDocument(d), PermissionLevel.admin, "see the shares of the document");
      foreach (sh; s.shares.findAll(ctx.tenant))
        if (sh.documentId == d.id)
          views ~= ShareView.from(sh, d.name, now);
    } else {
      Document[string] docs;
      foreach (d; s.documents.findAll(ctx.tenant))
        docs[d.id.value] = d;
      foreach (sh; s.shares.findAll(ctx.tenant)) {
        auto d = sh.documentId.value in docs;
        if (d is null)
          continue;
        // own shares, shares with me, or shares of documents I administer
        if (sh.createdBy == ctx.user || (sh.shareType == ShareType.internal && sh.sharedWith.toLower == ctx.userName.toLower)
            || satisfies(ctx.ofDocument(*d), PermissionLevel.admin))
          views ~= ShareView.from(sh, d.name, now);
      }
    }
    views.sort!((a, b) => a.createdAt > b.createdAt);
    return views;
  }

  CreatedShare create(const Principal principal, ShareInput input) {
    auto ctx = access.context(principal);
    auto d = ctx.document(input.documentId);
    AccessContext.demand(ctx.ofDocument(d), PermissionLevel.admin, "share the document");
    auto now = nowMillis();

    Share sh;
    sh.id = ShareId(newId());
    sh.tenantId = ctx.tenant;
    sh.documentId = d.id;
    sh.shareType = input.shareType;
    sh.sharedWith = input.sharedWith.strip;
    sh.permissionLevel = input.permissionLevel;
    sh.expiresAt = input.expiresAt;
    sh.note = input.note.strip;
    sh.createdBy = ctx.user;
    sh.createdAt = now;
    sh.updatedAt = now;
    ensureValid(sh);
    if (sh.expiresAt != 0 && sh.expiresAt <= now)
      throw new ValidationException("expiresAt must be in the future");

    CreatedShare result;
    if (sh.isLink) {
      if (!settings.linksEnabled)
        throw new ValidationException("Link shares are disabled on this service");
      if (!d.hasContent)
        throw new ValidationException("Only documents with content can be shared by link");
      auto maxExpiry = now + settings.maxLinkDays * millisPerDay;
      if (sh.expiresAt == 0)
        sh.expiresAt = maxExpiry;
      else if (sh.expiresAt > maxExpiry)
        throw new ValidationException("Link shares expire after at most " ~ settings.maxLinkDays.to!string ~ " days");
      result.token = secrets.randomToken(32);
      sh.tokenHash = secrets.sha256Hex(result.token);
    } else {
      // a share does not lower an existing permission and cannot exceed the sharer's own
      AccessContext.demand(ctx.ofDocument(d), sh.permissionLevel, "share with this permission level");
      foreach (other; s.shares.findAll(ctx.tenant))
        if (other.documentId == d.id && other.shareType == ShareType.internal && other.isUsable(now)
            && sameName(other.sharedWith, sh.sharedWith))
          throw new ConflictException("The document is already shared with '" ~ sh.sharedWith ~ "'");
    }
    s.shares.save(sh);
    result.share = ShareView.from(sh, d.name, now);
    return result;
  }

  ShareView revoke(const Principal principal, string id) {
    auto ctx = access.context(principal);
    auto sh = manageable(ctx, id);
    auto now = nowMillis();
    sh.status = ShareStatus.revoked;
    sh.updatedAt = now;
    s.shares.save(sh);
    return ShareView.from(sh, documentName(ctx.tenant, sh.documentId), now);
  }

  void remove(const Principal principal, string id) {
    auto ctx = access.context(principal);
    auto sh = manageable(ctx, id);
    s.shares.remove(ctx.tenant, sh.id.value);
  }

  PublicShareView resolve(string token) {
    Document d;
    auto sh = usableLink(token, d);
    PublicShareView v;
    v.documentName = d.name;
    v.fileName = d.name;
    v.mimeType = d.mimeType;
    v.fileSize = d.fileSize;
    v.versionLabel = d.versionLabel;
    v.expiresAt = sh.expiresAt;
    v.note = sh.note;
    return v;
  }

  ContentDownload downloadShared(string token) {
    Document d;
    auto sh = usableLink(token, d);
    auto content = loadContent(s, sh.tenantId, d, d.currentVersionId.value);
    sh.accessCount++;
    sh.lastAccessedAt = nowMillis();
    s.shares.save(sh);
    return content;
  }

  // ── helpers ─────────────────────────────────────────────────────────────

  /// Shares can be managed by their creator and by admins of the document.
  private Share manageable(AccessContext ctx, string id) {
    Share sh;
    if (!s.shares.tryFind(ctx.tenant, id, sh))
      throw new NotFoundException("Share", id);
    Document d;
    if (s.documents.tryFind(ctx.tenant, sh.documentId.value, d)) {
      if (sh.createdBy != ctx.user)
        AccessContext.demand(ctx.ofDocument(d), PermissionLevel.admin, "manage this share");
    } else if (sh.createdBy != ctx.user)
      throw new NotFoundException("Share", id);
    return sh;
  }

  private Share usableLink(string token, out Document d) {
    enum invalid = "This link is invalid, expired or has been revoked";
    Share sh;
    if (token.strip.length < 16 || !s.shares.tryFindByTokenHash(secrets.sha256Hex(token.strip), sh) || !sh.isLink
        || !sh.isUsable(nowMillis()) || !s.documents.tryFind(sh.tenantId, sh.documentId.value, d) || !d.hasContent)
      throw new NotFoundException("Share link", invalid);
    return sh;
  }

  private string documentName(TenantId tenant, DocumentId id) {
    Document d;
    return s.documents.tryFind(tenant, id.value, d) ? d.name : "";
  }
}
