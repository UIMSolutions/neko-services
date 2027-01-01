/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The text form of instances and calculation views, for files and for the API. Enumerations are names, so that the text
/// stays readable and a new value does not break old files. Missing fields get defaults (@optional).
module neko.services.database.domain.services.documents;

import neko.services.database.domain.entities;
import neko.services.database.domain.enumerations;
import neko.services.database.domain.types;
import std.algorithm : map;
import std.array : array;
import vibe.data.serialization : optional;

@safe:

struct InstanceRecord {
    string name;
    @optional string description;
    @optional string performanceClass = "memory";
    @optional size_t memoryGb = 32;
    @optional size_t storageGb = 120;
    @optional bool nseEnabled;
    @optional size_t ecnNodes;
    @optional string region;
    @optional string version_;
    @optional string createdAt, createdBy, updatedAt;
}

struct CalcJoinRecord {
    string table;
    @optional string alias_;
    @optional bool left;
    string leftColumn, rightColumn;
}

struct CalcAttributeRecord {
    string column;
    @optional string label, description;
}

struct CalcMeasureRecord {
    string column;
    @optional string aggregation = "sum";
    @optional string label, description;
}

struct CalcViewRecord {
    string name;
    @optional string label, description;
    @optional string viewType = "cube";
    string baseTable;
    @optional string baseAlias;
    @optional CalcJoinRecord[] joins;
    @optional CalcAttributeRecord[] attributes;
    @optional CalcMeasureRecord[] measures;
    @optional string filter;
    @optional string createdAt, createdBy, updatedAt;
}

InstanceRecord toRecord(DatabaseInstance i) {
    return InstanceRecord(i.name, i.description, enumName(i.performanceClass), i.memoryGb, i.storageGb, i.nseEnabled,
        i.ecnNodes, i.region, i.version_, i.createdAt, i.createdBy, i.updatedAt);
}

DatabaseInstance toDomain(InstanceRecord r) {
    DatabaseInstance i;
    i.name = r.name;
    i.description = r.description;
    i.performanceClass = parseEnum!PerformanceClass(r.performanceClass.length ? r.performanceClass : "memory");
    i.memoryGb = r.memoryGb;
    i.storageGb = r.storageGb;
    i.nseEnabled = r.nseEnabled;
    i.ecnNodes = r.ecnNodes;
    i.region = r.region;
    if (r.version_.length)
        i.version_ = r.version_;
    i.createdAt = r.createdAt;
    i.createdBy = r.createdBy;
    i.updatedAt = r.updatedAt;
    return i;
}

CalcViewRecord toRecord(CalculationView v) {
    return CalcViewRecord(v.name, v.label, v.description, enumName(v.viewType), v.baseTable, v.baseAlias,
        v.joins.map!(j => CalcJoinRecord(j.table, j.alias_, j.left, j.leftColumn, j.rightColumn)).array,
        v.attributes.map!(a => CalcAttributeRecord(a.column, a.label, a.description)).array, v.measures.map!(m => CalcMeasureRecord(m.column, enumName(m.aggregation), m.label,
            m.description)).array, v.filter, v.createdAt, v.createdBy, v.updatedAt);
}

CalculationView toDomain(CalcViewRecord r) {
    CalculationView v;
    v.name = r.name;
    v.label = r.label;
    v.description = r.description;
    v.viewType = parseEnum!CalcViewType(r.viewType.length ? r.viewType : "cube");
    v.baseTable = r.baseTable;
    v.baseAlias = r.baseAlias;
    foreach (j; r.joins)
        v.joins ~= CalcJoin(j.table, j.alias_, j.left, j.leftColumn, j.rightColumn);
    foreach (a; r.attributes)
        v.attributes ~= CalcAttribute(a.column, a.label, a.description);
    foreach (m; r.measures)
        v.measures ~= CalcMeasure(m.column, parseEnum!Aggregation(m.aggregation.length ? m.aggregation : "sum"),
            m.label, m.description);
    v.filter = r.filter;
    v.createdAt = r.createdAt;
    v.createdBy = r.createdBy;
    v.updatedAt = r.updatedAt;
    return v;
}
