/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blob stores: one per storage technology, all behind IBlobStore.
module neko.services.database.persistence.storages.blobs;

public:
    import neko.services.database.persistence.storages.blobs.factory;
    import neko.services.database.persistence.storages.blobs.file;
    import neko.services.database.persistence.storages.blobs.memory;
    import neko.services.database.persistence.storages.blobs.mongo;
    import neko.services.database.persistence.storages.blobs.postgres;
    import neko.services.database.persistence.storages.blobs.scoped;
    import neko.services.database.persistence.storages.blobs.sqlite;
