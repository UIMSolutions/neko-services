module neko.services.database.application.dtos;

import neko.services.database.domain.types.queryresult : QueryResult;

struct ConsoleItem {
    string statement;
    // Application DTO uses the server's domain result, not a GUI-specific REST model.
    QueryResult result;
    string error;
}

struct ConsoleResults {
    ConsoleItem[] items;
    bool transactionOpen;
}

unittest {
    ConsoleItem item;
    item.result.message = "complete";
    assert(item.result.message == "complete");
}
