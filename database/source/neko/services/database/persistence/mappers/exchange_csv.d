/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// One table as CSV (RFC 4180, comma, CRLF, header line). An empty field is NULL, "" is the empty text. The form has no types:
/// an existing table decides, otherwise they are guessed from the values.
module neko.services.database.persistence.mappers.exchange_csv;

import neko.services.database.domain.types.exchange;
import neko.services.database.ports.gateways.exchange_format : IExchangeFormat;
import std.array : appender, replace;
import std.conv : to;
import std.exception : enforce;
import std.string : indexOfAny, startsWith;

@safe:

final class CsvExchangeFormat : IExchangeFormat {
    string name() const { return "csv"; }
    string contentType() const { return "text/csv; charset=utf-8"; }
    bool manyTables() const { return false; }

    string encode(const ExchangeTable[] tables) {
        enforce(tables.length == 1, "The format csv holds exactly one table: choose one");
        auto r = appender!string;
        foreach (i, c; tables[0].columns)
            r ~= (i ? "," : "") ~ c;
        r ~= "\r\n";
        foreach (row; tables[0].rows) {
            foreach (i, cell; row)
                r ~= (i ? "," : "") ~ field(cell);
            r ~= "\r\n";
        }
        return r[];
    }

    ExchangeTable[] decode(string content) {
        if (content.startsWith("\uFEFF"))
            content = content[3 .. $];
        auto lines = parse(content);
        enforce(lines.length, "CSV: the header line with the column names is missing");
        ExchangeTable t;
        foreach (c; lines[0])
            t.columns ~= c.text;
        foreach (n, line; lines[1 .. $])
            enforce(line.length == t.columns.length, "CSV: record " ~ (n + 2).to!string ~ " has " ~ line.length.to!string
                    ~ " fields, the header has " ~ t.columns.length.to!string);
        t.rows = lines[1 .. $];
        return [t];
    }
}

private string field(const ExchangeCell c) {
    if (c.isNull)
        return "";
    if (c.text.length && c.text.indexOfAny(",\"\r\n") < 0 && c.text[0] != ' ' && c.text[$ - 1] != ' ')
        return c.text;
    return `"` ~ c.text.replace(`"`, `""`) ~ `"`;
}

private ExchangeCell[][] parse(string s) {
    ExchangeCell[][] records;
    ExchangeCell[] record;
    size_t i;
    while (i < s.length) {
        if (s[i] == '"') {
            auto text = appender!string;
            immutable line = records.length + 1;
            for (++i;; ++i) {
                enforce(i < s.length, "CSV: record " ~ line.to!string ~ ": a quote is not closed");
                if (s[i] == '"') {
                    if (i + 1 < s.length && s[i + 1] == '"')
                        ++i;
                    else
                        break;
                }
                text ~= s[i];
            }
            ++i;
            enforce(i >= s.length || s[i] == ',' || s[i] == '\n' || s[i] == '\r',
                "CSV: record " ~ line.to!string ~ ": text after a closing quote");
            record ~= ExchangeCell(text[]);
        } else {
            auto start = i;
            while (i < s.length && s[i] != ',' && s[i] != '\n' && s[i] != '\r')
                ++i;
            record ~= ExchangeCell(s[start .. i], i == start);
        }
        if (i < s.length && s[i] == ',') {
            if (++i == s.length)
                record ~= ExchangeCell("", true); // ends with a comma
            continue;
        }
        if (i < s.length && s[i] == '\r')
            ++i;
        if (i < s.length && s[i] == '\n')
            ++i;
        records ~= record;
        record = null;
    }
    if (record.length)
        records ~= record;
    return records;
}

unittest {
    import neko.services.database.persistence.mappers.exchange_json : sampleTable;
    import std.exception : assertThrown;

    auto f = new CsvExchangeFormat;
    auto sample = sampleTable;
    auto back = f.decode(f.encode([sample]));
    assert(back[0].columns == sample.columns && back[0].rows == sample.rows && back[0].types.length == 0);
    assert(f.decode("\uFEFFa,b\n1,\n\"\",2")[0].rows == [[ExchangeCell("1"), ExchangeCell("", true)], [ExchangeCell(""), ExchangeCell("2")]]);
    assert(f.decode("a,b\n1,")[0].rows == [[ExchangeCell("1"), ExchangeCell("", true)]]);
    assert(f.decode("a\n\n1\n")[0].rows == [[ExchangeCell("", true)], [ExchangeCell("1")]]); // one column: an empty line is NULL
    foreach (bad; ["", "a,b\n1\n", "a\n\"x", "a\n\"x\"y\n"])
        assertThrown(f.decode(bad), bad);
}
