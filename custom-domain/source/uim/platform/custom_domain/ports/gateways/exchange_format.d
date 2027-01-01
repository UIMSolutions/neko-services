/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: a file format of exports and imports.
module uim.platform.custom_domain.ports.gateways.exchange_format;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

interface IExchangeFormat {
  DataFormat format() const;
  /// CSV takes exactly one table.
  string encode(const ExchangeDocument document);
  /// resource: the resource of a CSV text; JSON and YAML name theirs.
  /// Throws invalid for texts of another format and for unknown resources.
  ExchangeDocument decode(string text, string resource);
}
