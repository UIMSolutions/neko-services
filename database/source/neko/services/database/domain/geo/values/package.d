/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
/// Value objects: immutable, validated, compared by value.
// Adapted for Neko Database from uim-databases/geodb. Layer imports changed.
module neko.services.database.domain.geo.values;

public {
  import neko.services.database.domain.geo.values.point;
  import neko.services.database.domain.geo.values.bounds;
  import neko.services.database.domain.geo.values.distance;
}
