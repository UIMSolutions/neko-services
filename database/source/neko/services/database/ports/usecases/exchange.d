/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: export and import of tables of the tenant of the caller.
module neko.services.database.ports.usecases.exchange;

import neko.services.database.application.dtos.exchange;

@safe:

interface IExchangeUseCase {
    /// Names of the known formats.
    string[] formats();
    /// `tables` empty: all tables that the caller may see.
    ExportResult exportTables(string format, string[] tables);
    /// All or nothing: an error in one row leaves the database as it was.
    ImportReport importTables(ImportRequest request);
}
