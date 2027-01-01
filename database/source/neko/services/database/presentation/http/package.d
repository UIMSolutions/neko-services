/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Allgemeine HTTP-Endpunkte: SQL, Gesundheit, Serverinfo.
module neko.services.database.presentation.http;

public:
    import neko.services.database.presentation.http.sqlapi;
    import neko.services.database.presentation.http.gate;
    import neko.services.database.presentation.http.health;
    import neko.services.database.presentation.http.responses;
    import neko.services.database.presentation.http.language;
