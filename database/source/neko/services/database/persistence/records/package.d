/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Technische Datensätze der Cloud-Ablage (hdb-cloud.json). Aufzählungen stehen als Namen darin, damit die Datei
/// lesbar bleibt und neue Werte alte Dateien nicht ungültig machen. Fehlende Felder bekommen Vorgaben (@optional).
module neko.services.database.persistence.records;

import neko.services.database.domain.entities.binding : ServiceBinding;
import neko.services.database.domain.entities.dataproduct : InstalledProduct;
import neko.services.database.domain.entities.workload : WorkloadClass, WorkloadMapping;
import neko.services.database.domain.types.monitoring : TraceSettings;
import vibe.data.serialization : optional;

public import neko.services.database.domain.services.documents : CalcViewRecord, InstanceRecord;

@safe:

enum int cloudFormatVersion = 1;

struct TenantStateRecord {
    @optional WorkloadClass[] workloadClasses;
    @optional WorkloadMapping[] workloadMappings;
    @optional CalcViewRecord[] views;
    @optional ServiceBinding[] bindings;
    @optional InstalledProduct[] products;
    @optional TraceSettings trace;
}

struct CloudStateRecord {
    @optional int formatVersion = cloudFormatVersion;
    @optional InstanceRecord[] instances;
    @optional TenantStateRecord[string] tenants;
}
