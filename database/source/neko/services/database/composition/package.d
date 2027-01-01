/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root: the only place where adapters and core are put together.
///   container  everything behind the ports: storage, tenants, use cases, periodic jobs
///   host       the HTTP server of the modes multi, single and desktop, from the start to the orderly end
///   gateway    one address in front of several servers
///   desktop    the host plus a window (only in the program "desktop")
module neko.services.database.composition;

public:
    import neko.services.database.composition.container;
    import neko.services.database.composition.gateway;
    import neko.services.database.composition.host;
