/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Einstieg des Admin-Clients (Webview): dub run --config=gui -- --server=http://localhost:8080
/// Ohne Webview: dub run --config=gui-browser -- --server=http://localhost:8080 --open
module gui;

import neko.services.database.presentation.gui;

int main(string[] args) {
    return runAdminClient(args);
}
