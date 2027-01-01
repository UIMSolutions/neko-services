/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The window of the desktop mode (WebKitGTK through the library webview).
module neko.services.database.presentation.webview.window;

version (HdbDesktop):

import std.exception : enforce;
import std.string : toStringz;
import webview;

/// Shows the address until the user closes the window. Must run in the main thread.
void showWindow(string title, string url) {
    auto window = webview_create(0, null);
    enforce(window !is null, "Cannot open a window. Is a graphical session available?");
    scope (exit)
        webview_destroy(window);
    webview_set_title(window, title.toStringz);
    webview_set_size(window, 1360, 900, webview_hint_t.WEBVIEW_HINT_NONE);
    webview_navigate(window, url.toStringz);
    webview_run(window);
}
