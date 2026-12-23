/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// On-disk layout of a collection file: { "kind": ..., "version": 1, "records": [ ... ] }.
module uim.platform.portal.persistence.records.document;

import vibe.data.json : Json;

@safe:

enum collectionFormatVersion = 1;

struct CollectionDocument {
  string kind;
  int version_ = collectionFormatVersion;
  Json[] records;
}
