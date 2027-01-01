module neko.services.database.domain.types.queryresult;

import neko.services.database.base;
import neko.services.database.domain;

import uim.core.mixins.version_ : ShowModule;
mixin(ShowModule!());

@safe:

struct QueryResult {
    string[] columns;
    Value[][] rows;
    long affected;
    string message;
    string transaction; // gesetzt von BEGIN
}