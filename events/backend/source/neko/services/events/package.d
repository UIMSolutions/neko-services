/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// SAP Event Mesh style service: messaging services with namespaces, message
/// clients, queues with topic subscriptions, webhooks (push delivery), event
/// channels and client bindings — plus topic based publishing, queue
/// consumption, redelivery and dead-lettering.
///
/// Layers (hexagonal / clean architecture):
///   domain → ports → application → persistence / infrastructure → presentation
module neko.services.events;

public {
  import neko.services.service;

  import neko.services.events.domain;
  import neko.services.events.ports;
  import neko.services.events.application;
  import neko.services.events.persistence;
  import neko.services.events.infrastructure;
  import neko.services.events.presentation;
}
