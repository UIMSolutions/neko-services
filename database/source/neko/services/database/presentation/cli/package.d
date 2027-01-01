/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Kommandozeile: SQL-Shell und Skripte (Programm hdb-cli, dub run --config=cli), entweder gegen eine Datenbank
/// im eigenen Prozess oder als Client eines laufenden Servers. Die Shell kennt nur ISqlUseCase; HdbSqlClient (REST)
/// und RemoteSqlClient (Unix-Socket) setzen es für entfernte Server um. Die übrigen Befehle stehen in commands.d.
module neko.services.database.presentation.cli;

public:
    import neko.services.database.presentation.cli.console;
    import neko.services.database.presentation.cli.format;
    import neko.services.database.presentation.cli.interfaces;
    import neko.services.database.presentation.cli.options;
    import neko.services.database.presentation.cli.remote;
    import neko.services.database.presentation.cli.shell;
    import neko.services.database.presentation.cli.statements;
    import neko.services.database.presentation.cli.cloud;
    import neko.services.database.presentation.cli.cloud_http;
    import neko.services.database.presentation.cli.commands;
