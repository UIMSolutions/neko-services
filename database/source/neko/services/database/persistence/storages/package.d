/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Technische Ablagen: Dateien für Mandanten, Benutzer, Rollen, Protokolle und das Anweisungsprotokoll.
module neko.services.database.persistence.storages;

public:
    import neko.services.database.persistence.storages.blobs;
    import neko.services.database.persistence.storages.memory_log_store;
    import neko.services.database.persistence.storages.log_store;
    import neko.services.database.persistence.storages.replication_store;
    import neko.services.database.persistence.storages.statement_log;
    import neko.services.database.persistence.storages.tenant_storage;
    import neko.services.database.persistence.storages.tenant_store;
    import neko.services.database.persistence.storages.user_store;
    import neko.services.database.persistence.storages.cloud_store;
    import neko.services.database.persistence.storages.monitoring_store;
