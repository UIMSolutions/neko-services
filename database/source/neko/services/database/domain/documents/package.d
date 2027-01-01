/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
/// Domain layer (innermost ring): business rules only; depends on Phobos alone, never on vibe.d or outer layers.
// Adapted for Neko Database from uim-databases/object. Module namespace changed.
module neko.services.database.domain.documents;

public {
  import neko.services.database.domain.documents.exceptions;
  import neko.services.database.domain.documents.enumerations;
  import neko.services.database.domain.documents.types;
  import neko.services.database.domain.documents.services;
  import neko.services.database.domain.documents.entities;
}
