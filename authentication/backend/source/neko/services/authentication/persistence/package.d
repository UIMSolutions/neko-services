/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Persistence layer: repository implementations (driven adapters of the
/// repository ports), storage drivers, record mappers and record schemas.
module neko.services.authentication.persistence;

public {
  import neko.services.authentication.persistence.records;
  import neko.services.authentication.persistence.mappers;
  import neko.services.authentication.persistence.storages;
  import neko.services.authentication.persistence.repositories;
}
