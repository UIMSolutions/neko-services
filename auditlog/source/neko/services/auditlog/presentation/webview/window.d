/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.webview.window;

import std.string : fromStringz, toStringz;
import webview;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.web;

@safe:

/// Shows an address in a native window and returns when the user closes it.
/// Must run in the main thread, because GTK and Cocoa demand it.
void showWindow(string title, string url) @trusted {
  auto w = webview_create(0, null);
  if (w is null)
    throw new AuditLogException("The WebView could not be created (is a display available?)");
  scope (exit)
    webview_destroy(w);
  webview_set_title(w, title.toStringz);
  webview_set_size(w, 1280, 800, webview_hint_t.WEBVIEW_HINT_NONE);
  webview_navigate(w, url.toStringz);
  webview_run(w);
}

private extern (C) const(char)* g_get_user_special_dir(int directory) nothrow @nogc;

/// The user's download directory as the desktop defines it.
string downloadDirectory() @trusted {
  enum download = 2; // G_USER_DIRECTORY_DOWNLOAD
  auto dir = g_get_user_special_dir(download);
  return dir is null ? "" : dir.fromStringz.idup;
}
