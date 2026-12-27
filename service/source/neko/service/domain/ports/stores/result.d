module neko.service.domain.ports.stores.result;

import neko.service;

mixin(ShowModule!());

@safe:

struct StoreResult {
    bool success;
    string message;
}