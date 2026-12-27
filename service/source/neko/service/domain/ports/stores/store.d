module neko.service.domain.ports.stores.store;

import neko.service;

mixin(ShowModule!());

@safe:

interface IStore {

    size_t count();

}