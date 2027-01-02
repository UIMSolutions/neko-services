/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.dashboard;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

struct DashboardPanel {
  string id;
  string title;
  PanelType panelType = PanelType.logView;
  string query;
  int positionX;
  int positionY;
  int width = 6;
  int height = 4;
}

struct Dashboard {
  mixin TenantScoped!DashboardId;

  string name;
  string description;
  bool isDefault;
  DashboardPanel[] panels;
}
