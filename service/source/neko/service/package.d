/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Umbrella module of the service library.
///
/// The generic protocol adapters from the neko port are opt-in and must be imported
/// explicitly, so their names never clash with service specific adapters:
///   import neko.service.presentation.odata;  // OData v2/v4 (Fiori)
///   import neko.service.presentation.cli;    // command line
///   import neko.service.presentation.gui;    // GtkD desktop GUI
module neko.service;

public:
  import uim.core;
  import uim.oop;
  import uim.errors;

  import neko.service.application;
  import neko.service.classes;
  import neko.service.config;
  import neko.service.domain;
  import neko.service.infrastructure;
  import neko.service.exceptions;
  import neko.service.helpers;
  import neko.service.i18n;
  import neko.service.interfaces;
  import neko.service.loggers;
  import neko.service.mixins;
  import neko.service.ports;
  import neko.service.persistence;
  import neko.service.presentation;
  import neko.service.tests;
  import neko.service.udas;
  import neko.service.vibeservice;

