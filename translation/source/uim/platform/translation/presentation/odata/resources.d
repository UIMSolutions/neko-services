/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The resources as REST paths and commands, with their entity sets and actions.
module uim.platform.translation.presentation.odata.resources;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

struct ResourceAction {
  string name; /// path segment and verb, e.g. "set-translation"
  string odataAction; /// e.g. "SetTranslationProjectText"
}

struct ResourceInfo {
  string path; /// e.g. "projects"
  string entitySet; /// e.g. "TranslationProjects"
  ResourceAction[] actions;
}

ResourceInfo[] resourceInfos() pure {
  return [
    ResourceInfo("projects", "TranslationProjects", [
      ResourceAction("activate", "ActivateTranslationProject"), ResourceAction("translate", "TranslateTranslationProject"),
      ResourceAction("archive", "ArchiveTranslationProject"), ResourceAction("reopen", "ReopenTranslationProject")
    ]),
    ResourceInfo("texts", "ProjectTexts", [
      ResourceAction("translate", "TranslateProjectText"), ResourceAction("set-translation", "SetTranslationProjectText"),
      ResourceAction("review", "ReviewProjectText"), ResourceAction("finish-post-editing", "FinishPostEditingProjectText"),
      ResourceAction("send-back", "SendBackProjectText")
    ]),
    ResourceInfo("glossaries", "GlossaryEntries"),
    ResourceInfo("company-mltrs", "CompanyMltrs", [ResourceAction("activate", "ActivateCompanyMltr")]),
    ResourceInfo("jobs", "TranslationJobs", [
      ResourceAction("process", "ProcessTranslationJob"), ResourceAction("cancel", "CancelTranslationJob"),
      ResourceAction("retry", "RetryTranslationJob")
    ]),
    ResourceInfo("languages", "Languages"), ResourceInfo("domains", "TranslationDomains"), ResourceInfo("text-types", "TextTypes"),
    ResourceInfo("providers", "Providers"), ResourceInfo("tenants", "Tenants"),
    ResourceInfo("users", "Users", [ResourceAction("unlock", "UnlockUser")]), ResourceInfo("roles", "Roles"),
    ResourceInfo("logs", "LogEntries")
  ];
}

/// The catalog of the resources: paths, attributes and actions.
Json resourceCatalog(ODataServiceModel model, string root) @trusted {
  auto items = Json.emptyArray;
  foreach (r; resourceInfos) {
    auto set = model.find(r.entitySet);
    auto attributes = Json.emptyArray;
    foreach (p; set.properties)
      if (!p.computed)
        attributes ~= Json(["name": Json(p.name), "type": Json(p.edmType), "label": Json(p.label), "mandatory": Json(!p.nullable)]);
    auto actions = Json.emptyArray;
    foreach (a; r.actions)
      actions ~= Json([
        "name": Json(a.name), "odataAction": Json(a.odataAction),
        "parameters": Json(model.findAction(a.odataAction).parameters.filter!(p => p.name != "id").map!(p => Json(p.name)).array)
      ]);
    items ~= Json([
      "path": Json(root ~ "/" ~ r.path), "odataEntitySet": Json(r.entitySet), "title": Json(set.typeNamePlural),
      "creatable": Json(set.insertable), "updatable": Json(set.updatable), "deletable": Json(set.deletable),
      "attributes": attributes, "actions": actions
    ]);
  }
  return Json(["items": items]);
}

///
unittest {
  auto model = translationModel();
  foreach (r; resourceInfos) {
    assert(model.find(r.entitySet) !is null, r.entitySet);
    foreach (a; r.actions)
      assert(model.findAction(a.odataAction) !is null, a.odataAction);
  }
  assert(resourceCatalog(model, "/api")["items"].length == resourceInfos.length);
}
