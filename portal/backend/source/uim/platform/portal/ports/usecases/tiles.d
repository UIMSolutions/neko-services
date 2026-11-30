/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.ports.usecases.tiles;

import neko.services.portal;

mixin(ShowModule!());

@safe:

/// Tiles (app launchers) of a catalog.
interface IManageTilesUseCase : IManageResource!(PortalTile, TileId, CreateTileRequest, UpdateTileRequest) {
}
