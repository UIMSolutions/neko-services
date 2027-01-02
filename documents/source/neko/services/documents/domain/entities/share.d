/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.domain.entities.share;

import neko.services.documents.domain.entities.base;
import neko.services.documents.domain.enumerations;
import neko.services.documents.domain.types;

@safe:

/// Shared access to a document.
///
/// internal shares grant a tenant user a permission level; external / public
/// shares are read-only links identified by a random token of which only the
/// SHA-256 hash is stored.
struct Share {
  mixin TenantScoped!ShareId;

  DocumentId documentId;
  ShareType shareType = ShareType.internal;
  /// user name (internal), e-mail (external) or empty (public)
  string sharedWith;
  PermissionLevel permissionLevel = PermissionLevel.read;
  ShareStatus status = ShareStatus.active;
  /// epoch millis, 0 = no expiry (internal shares only)
  long expiresAt;
  string note;
  /// SHA-256 of the link token (external / public); never exposed
  string tokenHash;
  long accessCount;
  long lastAccessedAt;

  bool isLink() const pure nothrow @nogc {
    return shareType != ShareType.internal;
  }

  bool isExpired(long now) const pure nothrow @nogc {
    return expiresAt > 0 && now >= expiresAt;
  }

  /// Status as of `now` (an active share past its expiry is expired).
  ShareStatus effectiveStatus(long now) const pure nothrow @nogc {
    if (status == ShareStatus.active && isExpired(now))
      return ShareStatus.expired;
    return status;
  }

  bool isUsable(long now) const pure nothrow @nogc {
    return effectiveStatus(now) == ShareStatus.active;
  }
}
