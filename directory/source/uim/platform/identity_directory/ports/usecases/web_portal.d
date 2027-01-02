/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port of the self-service web interface (tabler.io, /ui).
///
/// The web adapter only sees this interface and its plain DTOs, never domain
/// entities or UsecaseResult. That keeps the Diet templates independent of
/// the domain model, and the web adapter testable with a stub.
module neko.services.directory.ports.usecases.web_portal;

@safe:

/// The signed-in user, as the web interface shows it.
struct WebAccount {
  string id;
  string tenant;
  string userName;
  string displayName;
  string givenName;
  string familyName;
  string title;
  string email;
  string preferredLanguage; /// "en", "de", ... ("" = not set)
  string timezone;
  string status; /// "active", "locked", ...
  string[] groups;
  string[] inheritedGroups;
  string passwordPolicy;
  bool mustChangePassword;
  long lastLoginAt; /// std time, 0 = never
  long passwordChangedAt; /// std time, 0 = never

  bool isNull() const {
    return id.length == 0;
  }

  /// Display name, else "Given Family", else the user name.
  string name() const {
    if (displayName.length)
      return displayName;
    auto full = givenName.length && familyName.length ? givenName ~ " " ~ familyName : givenName ~ familyName;
    return full.length ? full : userName;
  }

  /// Up to two letters for the avatar.
  string initials() const {
    import std.uni : toUpper;
    import std.utf : byDchar;
    import std.conv : to;

    dstring letters;
    foreach (word; [givenName, familyName])
      foreach (dchar c; word.byDchar) {
        letters ~= c;
        break;
      }
    if (letters.length == 0)
      foreach (dchar c; name.byDchar) {
        letters ~= c;
        break;
      }
    return letters.length ? letters.toUpper.to!string : "?";
  }
}

/// Outcome of a web command. `code` follows the use cases: 401 credentials
/// rejected, 404 not found, 409 conflict, 422 business rule violated.
struct WebOutcome {
  bool ok;
  int code;
  string message; /// detail from the use case (English), shown below the translated summary

  static WebOutcome success(string message = "") {
    return WebOutcome(true, 200, message);
  }

  static WebOutcome failure(int code, string message) {
    return WebOutcome(false, code, message);
  }
}

/// Kind of a notification; the web adapter picks icon, colour and text from it.
enum WebNotificationKind : string {
  signIn = "signIn",
  signInFailed = "signInFailed",
  passwordChanged = "passwordChanged",
  passwordReset = "passwordReset",
  passwordExpired = "passwordExpired",
  locked = "locked",
  unlocked = "unlocked",
  groupJoined = "groupJoined",
  groupLeft = "groupLeft",
  profileUpdated = "profileUpdated",
  other = "other",
}

/// An event that concerns the signed-in user.
struct WebNotification {
  string id;
  WebNotificationKind kind = WebNotificationKind.other;
  string subject; /// e.g. the group name for groupJoined
  string detail; /// original audit description (English)
  string ipAddress;
  long at; /// std time
}

/// One search result.
struct WebSearchHit {
  string kind; /// "user" or "group"
  string id;
  string title;
  string subtitle;
}

/// Self-service operations of the web interface.
interface IWebPortalService {
  /// Verify the password (lockout and audit happen in the use case).
  /// On success `account` is the signed-in user.
  WebOutcome signIn(string tenant, string userName, string password, string ipAddress, out WebAccount account);

  /// The current state of a user, or WebAccount.init if it no longer exists.
  WebAccount account(string tenant, string userId);

  /// Self-service password change: the current password is verified, the new one
  /// follows the user's password policy (length, classes, history).
  WebOutcome changePassword(string tenant, string userId, string currentPassword, string newPassword);

  /// Newest first; at most `limit` entries.
  WebNotification[] notifications(string tenant, string userId, size_t limit);

  /// Users and groups of the tenant whose names contain `query` (case-insensitive).
  WebSearchHit[] search(string tenant, string query, size_t limit);
}
