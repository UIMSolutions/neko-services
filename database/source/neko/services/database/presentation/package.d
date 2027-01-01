/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Präsentationsschicht: alle eingehenden Adapter. Die GtkD-Oberfläche (presentation.gui) ist ein eigenes Programm
/// und wird hier nicht eingebunden.
module neko.services.database.presentation;

public:
    import neko.services.database.presentation.cli;
    import neko.services.database.presentation.http;
    import neko.services.database.presentation.odata;
    import neko.services.database.presentation.rest;
    import neko.services.database.presentation.unix;
    version (HdbHeadless) {
    } else
        import neko.services.database.presentation.web;
    static import neko.services.database.presentation.i18n;
