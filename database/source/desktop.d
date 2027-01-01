/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Main program of `desktop`: the console in its own window, without login, for the current user.
module desktop;

import neko.services.database.composition.desktop : runDesktop;

/// The host closes everything itself. Without this, the last garbage collection would clean up timers of vibe.d after its
/// event loop is gone, which can crash the process at the very end.
extern (C) __gshared string[] rt_options = ["gcopt=cleanup:none"];

int main() {
    import std.stdio : stderr;

    try
        return runDesktop();
    catch (Exception e) {
        stderr.writeln("neko-database-desktop: ", e.msg);
        return 1;
    }
}
