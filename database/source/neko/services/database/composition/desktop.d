/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The desktop: the host in a second thread, on a free port of 127.0.0.1, and a window that shows its console.
/// There is no login. Only the window knows the key that opens the console, so other local users stay outside.
module neko.services.database.composition.desktop;

version (HdbDesktop):

import core.thread : Thread;
import neko.services.database.composition.host : DatabaseHost;
import neko.services.database.domain.services.about : productName;
import neko.services.database.infrastructure.configuration : DatabaseConfig, loadConfig, Switch;
import neko.services.database.presentation.webview.window : showWindow;
import std.concurrency : receiveOnly, send, thisTid;
import std.conv : to;
import std.path : buildPath, expandTilde;
import std.process : environment;
import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop, runTask;
import vibe.core.sync : createSharedManualEvent;

/// Settings of the current user: ~/.config/neko-database/config.json and HDB_* variables. Data: ~/.local/share/neko-database.
DatabaseConfig desktopConfig() {
    auto c = loadConfig(null, buildPath(directory("XDG_CONFIG_HOME", "~/.config"), "config.json"), &fixed);
    if (c.dataDir.length == 0)
        c.moveData(directory("XDG_DATA_HOME", "~/.local/share"));
    if (c.storage.length == 0)
        c.storage = "file";
    if (environment.get("HDB_DEFAULT_LANGUAGE", "").length == 0)
        c.defaultLanguage = systemLanguage();
    return c;
}

/// The window needs HTTP on the loopback, whatever the settings of a server on this computer say.
private void fixed(ref DatabaseConfig c) @safe {
    c.mode = "desktop";
    c.host = "127.0.0.1";
    c.port = c.httpsPort = 0;
    c.httpEnabled = Switch.on;
    c.httpsEnabled = Switch.off;
    c.tlsCertFile = c.tlsKeyFile = c.unixSocket = c.frontendDir = null;
}

/// Runs until the user closes the window. Call it in the main thread: GTK needs that one.
int runDesktop() {
    auto window = thisTid;
    auto closed = createSharedManualEvent();
    const opened = closed.emitCount;
    disableDefaultSignalHandlers(); // they would stop the server, but leave the window open
    auto server = new Thread({
        try {
            auto host = new DatabaseHost(desktopConfig);
            host.localUserName = userName();
            host.start();
            runTask(() nothrow {
                closed.waitUninterruptible(opened);
                try
                    host.stop();
                catch (Exception) { // ends anyway
                }
                exitEventLoop();
            });
            send(window, "http://127.0.0.1:" ~ host.port.to!string ~ "/admin/enter/" ~ host.entryKey, "");
            runEventLoop();
        } catch (Throwable e) // without an answer the main thread would wait forever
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
    showWindow(productName, started[0]);
    return 0;
}

private string directory(string variable, string fallback) {
    auto base = environment.get(variable, "");
    return buildPath(base.length ? base : expandTilde(fallback), "neko-database");
}

private string userName() {
    auto name = environment.get("USER", "");
    return name.length ? name : "local";
}

/// fr_FR.UTF-8 becomes fr; unknown languages become English.
private string systemLanguage() {
    import neko.services.database.presentation.i18n : isLanguage;

    foreach (variable; ["LC_ALL", "LC_MESSAGES", "LANG"]) {
        auto value = environment.get(variable, "");
        if (value.length >= 2)
            return isLanguage(value[0 .. 2]) ? value[0 .. 2] : "en";
    }
    return "en";
}
