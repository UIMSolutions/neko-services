/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Start des Admin-Clients: lokale Oberfläche auf 127.0.0.1 und ein Webview-Fenster darauf (webview/WebKitGTK,
/// WebKit auf macOS, WebView2 unter Windows). Die Konfiguration gui-browser baut ohne Webview und gibt nur die
/// Adresse aus, die man in einem Browser öffnet.
module neko.services.database.presentation.gui.controllers.window;

import neko.services.database.presentation.gui.controllers.app : AdminApp;
import neko.services.database.presentation.gui.controllers.http : serveLoopback;
import neko.services.database.presentation.gui.models.transport : CurlTransport;
import std.algorithm : startsWith;
import std.conv : to;
import std.stdio : stderr, stdout, writeln;

/// Startet den Client. Der Server kommt aus `--server=<url>` oder HDB_URL, sonst http://localhost:8080.
/// Weitere Optionen: `--port=<n>` (fester lokaler Port statt eines freien), `--debug` (Entwicklerwerkzeuge des
/// Webviews), `--open` (nur gui-browser: Adresse im Standardbrowser öffnen).
int runAdminClient(string[] args) {
    import std.process : environment;

    auto url = environment.get("HDB_URL", "http://localhost:8080");
    ushort port;
    bool debugTools, open;
    foreach (a; args[1 .. $]) {
        if (a.startsWith("--server="))
            url = a["--server=".length .. $];
        else if (a.startsWith("--port="))
            port = a["--port=".length .. $].to!ushort;
        else if (a == "--debug")
            debugTools = true;
        else if (a == "--open")
            open = true;
        else if (a == "--help" || a == "-h") {
            writeln("Usage: hdb-admin [--server=http://localhost:8080] [--port=N] [--debug] [--open]");
            return 0;
        } else {
            stderr.writeln("Unknown option: ", a);
            return 2;
        }
    }

    auto app = new AdminApp(new CurlTransport, url, randomKey());
    app.listenOn(serveLoopback(&app.handle, port));

    version (HdbAdminBrowser) {
        import core.thread : Thread;
        import core.time : hours;

        writeln("hdb Admin: open ", app.startUrl);
        writeln("The address contains this session's key; don't share it. Press Ctrl+C to stop.");
        stdout.flush();
        if (open) {
            import std.process : browse;

            browse(app.startUrl);
        }
        while (true)
            Thread.sleep(1.hours);
    } else {
        import std.string : toStringz;
        import webview;

        auto w = webview_create(debugTools ? 1 : 0, null);
        if (w is null) {
            stderr.writeln("No webview available. On Linux hdb-admin needs GTK 3 and WebKitGTK 4.1.");
            return 1;
        }
        scope (exit)
            webview_destroy(w);
        webview_set_title(w, "hdb Admin");
        webview_set_size(w, 1280, 820, webview_hint_t.WEBVIEW_HINT_NONE);
        webview_navigate(w, app.startUrl.toStringz);
        webview_run(w);
        return 0;
    }
}

/// 32 Zufallsbytes als Hex: der Schlüssel, mit dem nur das eigene Fenster die Oberfläche öffnen kann.
private string randomKey() {
    import std.digest : toHexString;
    import std.stdio : File;

    ubyte[32] bytes;
    version (Posix) {
        auto f = File("/dev/urandom", "rb");
        f.rawRead(bytes[]);
    } else version (Windows) {
        import core.sys.windows.windows;

        pragma(lib, "advapi32");
        extern (Windows) BOOLEAN SystemFunction036(PVOID, ULONG); // RtlGenRandom
        if (!SystemFunction036(bytes.ptr, bytes.length))
            throw new Exception("No random numbers available");
    } else
        static assert(false, "No source of random numbers for this platform");
    return toHexString(bytes).idup;
}
