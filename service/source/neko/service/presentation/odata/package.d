/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// OData adapters (opt-in: import neko.service.presentation.odata explicitly).
///
/// v2/v4 protocol helpers plus the generic OData v4 engine:
/// ---
/// auto engine = new ODataEngine(model).provide("Products", provider);
/// new ODataController(engine, "/odata/v4/demo").registerRoutes(router);
/// ---
module neko.service.presentation.odata;

public:
  import neko.service.presentation.odata.v2;
  import neko.service.presentation.odata.v4;

  import neko.service.presentation.odata.model;
  import neko.service.presentation.odata.query;
  import neko.service.presentation.odata.metadata;
  import neko.service.presentation.odata.resource;
  import neko.service.presentation.odata.batch;
  import neko.service.presentation.odata.engine;
  import neko.service.presentation.odata.values;
  import neko.service.presentation.odata.controller;
