/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The OData v4 model of the service and its binding to the ports.
module uim.platform.translation.presentation.odata;

public {
  import uim.platform.translation.presentation.odata.reflection;
  import uim.platform.translation.presentation.odata.model;
  import uim.platform.translation.presentation.odata.resources;
  import uim.platform.translation.presentation.odata.errors;
  import uim.platform.translation.presentation.odata.serializers;
  import uim.platform.translation.presentation.odata.payloads;
  import uim.platform.translation.presentation.odata.access_payloads;
  import uim.platform.translation.presentation.odata.access_rows;
  import uim.platform.translation.presentation.odata.engine;
  import uim.platform.translation.presentation.odata.filters;
}
