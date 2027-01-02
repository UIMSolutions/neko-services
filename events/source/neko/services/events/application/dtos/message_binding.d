/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.events.application.dtos.message_binding;

import neko.services.events;

mixin(ShowModule!());

@safe:

struct CreateMessageBindingRequest {
  TenantId tenantId;
  UserId actor;
  string id; /// optional, generated if empty

  string clientId;
  string queueId;
  string channelId;
  string name;
  string description;
  string permission;
}

struct UpdateMessageBindingRequest {
  TenantId tenantId;
  UserId actor;
  MessageBindingId id;

  Patch!(string) name;
  Patch!(string) description;
  Patch!(string) status;
  Patch!(string) permission;
}
