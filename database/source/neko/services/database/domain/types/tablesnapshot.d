/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.database.domain.types.tablesnapshot;

import neko.services.database.domain.enumerations.tablestorage : TableStorage;
import neko.services.database.domain.types.columndef : ColumnDef;
import neko.services.database.domain.types.value : Value;

@safe:

/// Stand einer Tabelle: alles, was eine Sicherung braucht.
struct TableSnapshot {
    string name;
    TableStorage storage;
    ColumnDef[] columns;
    Value[][] rows;
}
