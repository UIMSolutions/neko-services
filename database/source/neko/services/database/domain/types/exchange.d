/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Tables on their way in or out of the database, between the file formats and the SQL core. Cells are text in the same
/// spelling that forms and SQL use, so every type survives exactly; the types are checked when rows are inserted.
module neko.services.database.domain.types.exchange;

@safe:

struct ExchangeCell {
    string text;
    bool isNull;
}

struct ExchangeTable {
    string name; /// empty if the format has no names (CSV)
    string storage; /// empty: MEMORY
    string[] columns;
    string[] types; /// one per column, or empty if the format has none (CSV)
    ExchangeCell[][] rows;
}
