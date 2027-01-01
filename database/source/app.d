/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Main program of `server` (everything) and `service` (version HdbHeadless: REST, OData and health without the console).
/// Settings: config/default.json, then environment variables, then VCAP_SERVICES (see infrastructure.configuration).
/// The parts are put together in neko.services.database.composition.
module app;

import neko.services.database.composition.host : runServer;

/// The host closes everything itself. Without this, the last garbage collection would clean up timers of vibe.d after its
/// event loop is gone, which can crash the process at the very end.
extern (C) __gshared string[] rt_options = ["gcopt=cleanup:none"];

int main(string[] args) @safe {
    import std.algorithm : canFind;

    if (args[1 .. $].canFind("--version")) {
        import neko.services.database.domain.services.about : productName, productVersion;
        import std.stdio : writeln;

        writeln(productName, " ", productVersion);
        return 0;
    }
    return runServer();
}
