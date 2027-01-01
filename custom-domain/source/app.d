/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of the programs. The build configuration decides which one it is:
///   server, service   CustomDomainServer, CustomDomainHeadless   see presentation.cli.arguments
///   desktop           CustomDomainDesktop                        see presentation.cli.arguments
///   cli               CustomDomainCli                            see presentation.cli.remote
module app;

version (CustomDomainCli) {
  int main(string[] args) {
    import uim.platform.custom_domain.presentation.cli.remote : runClient;

    return runClient(args[1 .. $]);
  }
} else {
  import uim.platform.custom_domain;

  int main(string[] args) {
    import core.sys.posix.sys.stat : umask;
    import std.stdio : stderr, writeln;

    umask(63); // 077: data, databases and backups hold password hashes, so only the owner may read them
    try {
      auto a = parseArguments(args[1 .. $]);
      switch (a.command) {
      case Command.help:
        writeln(usage);
        return 0;
      case Command.start:
        version (CustomDomainDesktop)
          return runDesktop();
        else
          return runHost(loadCustomDomainConfig());
      case Command.server, Command.service, Command.desktop:
        auto config = loadCustomDomainConfig(["mode": Json(a.command.to!string)]); // refuses the modes of the other programs
        version (CustomDomainDesktop)
          return runDesktop();
        else
          return runHost(config);
      default:
        auto config = loadCustomDomainConfig();
        if (config.storage == "memory")
          throw new Exception("CUSTOM_DOMAIN_STORAGE: with the storage 'memory' there is no data outside of the running service");
        auto lock = lockStorage(config);
        auto container = new CustomDomainContainer(config);
        stderr.writeln(runCommand(a, container.ports, config.defaultTenant)); // standard output may be the file
        return 0;
      }
    } catch (Exception e) {
      stderr.writeln(args[0], ": ", e.msg);
      return 1;
    }
  }
}
