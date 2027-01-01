/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Demo content for an empty tenant.
module uim.platform.translation.application.services.demo_data;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class DemoDataService : IDemoData {
  protected TranslationPorts ports;

  this(TranslationPorts ports) {
    this.ports = ports;
  }

  DemoDataResult seed(TenantId t, const Caller caller) {
    return seedDemoData(ports, t, Caller(caller.user, caller.scopes.dup, caller.trusted));
  }
}

private DemoDataResult seedDemoData(TranslationPorts ports, TenantId t, Caller caller) {
  caller.require(writeScope);
  if (ports.projects.list(t, caller).length || ports.glossary.list(t, caller).length || ports.jobs.list(t, caller).length)
    throw TranslationException.ruleViolation("rule.demoNotEmpty", t.value);

  foreach (term; [["de", "invoice", "Faktura"], ["fr", "invoice", "facture"], ["de", "customer", "Kunde"]])
    ports.glossary.create(createCommand(t, caller, "", GlossaryEntryInput("en", term[0], term[1], term[2], "", "", true)));

  ProjectInput p;
  p.name = "Webshop";
  p.description = "Demo project";
  p.targetLanguages = ["de", "fr", "es"];
  auto shop = ports.projects.create(createCommand(t, caller, "", p));
  size_t texts;
  ports.texts.bulk(() {
    foreach (x; [["BUTTON_SAVE", "Save", "uiText"], ["BUTTON_CANCEL", "Cancel", "uiText"], ["TITLE_ORDERS", "Customer order", "reportTitle"],
        ["MSG_INVOICE", "Invoice not found", "errorMessage"], ["MSG_WELCOME", "Welcome", "notification"]]) {
      ports.texts.create(createCommand(t, caller, "", ProjectTextInput(shop.id.value, x[0], x[1], x[2])));
      texts++;
    }
  });
  ports.projects.translate(t, shop.id, false, caller);

  JobInput j;
  j.sourceLanguage = "en";
  j.targetLanguage = "de";
  j.content = "Welcome\nPlease enter your password";
  ports.jobs.create(createCommand(t, caller, "", j));
  return DemoDataResult(1, texts, 3, 1);
}
