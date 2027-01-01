/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of the programs. The build configuration decides which one it is:
///   server, service   TranslationServer, TranslationHeadless   see presentation.cli.arguments
///   desktop           TranslationDesktop                        see presentation.cli.arguments
///   cli               TranslationCli                            see presentation.cli.remote
module app;

version (TranslationCli) {
  int main(string[] args) {
    import uim.platform.translation.presentation.cli.remote : runClient;

    return runClient(args[1 .. $]);
  }
} else {
  import uim.platform.translation;

  int main(string[] args) {
    import core.sys.posix.sys.stat : umask;
    import std.stdio : stderr, writeln;
    import vibe.core.log : LogLevel, setLogLevel;

    umask(63); // 077: data, databases and backups hold password hashes, so only the owner may read them
    try {
      auto a = parseArguments(args[1 .. $]);
      switch (a.command) {
      case Command.help:
        writeln(usage);
        return 0;
      case Command.start:
        version (TranslationDesktop)
          return runDesktop();
        else
          return runHost(loadTranslationConfig());
      case Command.server, Command.service, Command.desktop:
        auto config = loadTranslationConfig(["mode": Json(a.command.to!string)]); // refuses the modes of the other programs
        version (TranslationDesktop)
          return runDesktop();
        else
          return runHost(config);
      case Command.config:
        writeln(loadTranslationConfig().toMaskedJson.toPrettyString);
        return 0;
      default:
        setLogLevel(LogLevel.warn); // standard output may be the file
        auto config = loadTranslationConfig();
        if (config.storage == "memory")
          throw new Exception("TRANSLATION_STORAGE: with the storage 'memory' there is no data outside of the running service");
        auto lock = lockStorage(config);
        auto container = new TranslationContainer(config);
        stderr.writeln(runCommand(a, container.ports, config.defaultTenant));
        return 0;
      }
    } catch (UsageError e) {
      stderr.writeln(args[0], ": ", e.msg);
      return 2;
    } catch (Exception e) {
      stderr.writeln(args[0], ": ", e.msg);
      return 1;
    }
  }
}
