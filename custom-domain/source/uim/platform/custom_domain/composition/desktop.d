/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The desktop: the web console in its own window, without login, for the current user.
module uim.platform.custom_domain.composition.desktop;

version (CustomDomainDesktop):

import core.thread : Thread;
import std.concurrency : receiveOnly, send, thisTid;
import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop, runTask;
import vibe.core.sync : createSharedManualEvent;
import uim.platform.custom_domain.composition;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.presentation.webview.window;
import uim.platform.custom_domain.support;

/// Runs until the user closes the window. Call it in the main thread, GTK needs that one.
int runDesktop() {
  auto window = thisTid;
  auto closed = createSharedManualEvent();
  const opened = closed.emitCount;
  disableDefaultSignalHandlers(); // they would stop the server, but leave the window open
  auto server = new Thread({
    try {
      auto host = new CustomDomainHost(loadCustomDomainConfig([
          "mode": Json(desktopMode), "defaultLanguage": Json(systemLanguage)
        ], userConfigDir));
      host.start();
      runTask(() nothrow {
        closed.waitUninterruptible(opened);
        try
          host.stop();
        catch (Exception) { // ends anyway
        }
        exitEventLoop();
      });
      send(window, "http://127.0.0.1:" ~ host.port.to!string ~ consolePath ~ "/enter/" ~ host.container.security.desktop.entryKey, "");
      runEventLoop();
    } catch (Exception e)
      send(window, "", e.msg);
  });
  server.start();
  const started = receiveOnly!(string, string);
  if (started[1].length)
    throw new Exception(started[1]);
  scope (exit) {
    closed.emit();
    server.join();
  }
  showWindow("Custom Domain", started[0]);
  return 0;
}
