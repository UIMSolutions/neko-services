/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Input and output of the data exchange.
module neko.services.database.application.dtos.exchange;

@safe:

/// What happens to rows that a table already has.
enum ImportMode {
    append, /// keep them
    replace /// delete them first
}

struct ImportRequest {
    string format; /// json, yaml or csv
    string content;
    string table; /// target table for formats without names (CSV); otherwise: import only this one
    ImportMode mode;
    bool dryRun; /// check everything, change nothing
}

struct ImportedTable {
    string name;
    bool created;
    size_t rows;
}

struct ImportReport {
    ImportedTable[] tables;
    bool dryRun;
}

struct ExportResult {
    string format, fileName, contentType, content;
}
