/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Persistenzschicht: Umsetzungen der ausgehenden Ports für Tabellen, Protokolle, Benutzer und Mandanten.
module neko.services.database.persistence;

public:
    import neko.services.database.persistence.repositories;
    import neko.services.database.persistence.storages;
    import neko.services.database.persistence.records;
    import neko.services.database.persistence.mappers;
