module neko.services.database.application.dtos;

import neko.services.database.domain;

struct ConsoleItem {
    string statement;
    SqlOutcome result;
    string error;
}

struct ConsoleResults {
    ConsoleItem[] items;
    bool transactionOpen;
}