/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: a file format for the data exchange.
module neko.services.database.ports.gateways.exchange_format;

import neko.services.database.domain.types.exchange : ExchangeTable;

@safe:

interface IExchangeFormat {
    string name() const; /// json, yaml, csv
    string contentType() const;
    /// Whether a file can hold several tables.
    bool manyTables() const;
    string encode(const ExchangeTable[] tables);
    /// Throws if the text is not in this format.
    ExchangeTable[] decode(string content);
}
