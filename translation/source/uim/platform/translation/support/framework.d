/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The parts of uim-framework and vibe.d that the adapters use.
module uim.platform.translation.support.framework;

public {
  import vibe.data.json : Json, parseJsonString;

  import uim.service.ports.services.context : RequestContext;
  import uim.service.ports.services.entitysets : EntitySetException, IEntitySetProvider, IActionHandler,
    DelegateEntitySetProvider, DelegateActionHandler;
  import uim.service.ports.storages.documents : IDocumentStore;
  import uim.service.persistence.storages.documents.memory : MemoryDocumentStore;
  import uim.service.persistence.storages.documents.file : FileDocumentStore;
  import uim.service.infrastructure.security.context : ITokenVerifier, Hs256TokenVerifier, resolveRequestContext;
  import uim.service.infrastructure.security.rs256 : Rs256TokenVerifier;
  import uim.service.infrastructure.configuration.loader : loadServiceConfiguration, serviceCredentials, toEnvName;
  import uim.service.infrastructure.logging.structured : logStructured, withRequestLogging;
  import uim.service.presentation.odata.model : Edm, ODataServiceModel, ODataEntitySetDef, ODataComplexTypeDef,
    ODataActionDef, ODataPropertyDef;
  import uim.service.presentation.odata.engine : ODataEngine;
  import uim.service.presentation.odata.query : ODataPage, ODataQuery, ODataQueryException;
  import uim.service.presentation.odata.controller : ODataController;
}

/// True if the JSON value is an object.
bool isObject(const Json j) @safe nothrow {
  return j.type == Json.Type.object;
}
