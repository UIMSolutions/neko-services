/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Pages for backup, restore, export and import.
///
///   GET  {base}/data                                  the page
///   GET  {base}/data/export?resource=&format=         a file (Read)
///   GET  {base}/data/backup?scope=tenant|service      a file (Admin)
///   POST {base}/data/save/export | save/backup        desktop: the same as a file in the download folder
///   POST {base}/data/import                           multipart: file, resource, overwrite (Write)
///   POST {base}/data/restore                          multipart: file (Admin)
module uim.platform.custom_domain.presentation.web.data;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// vibe.d parses a form at the first access and throws if it is malformed or
/// a file name contains a path.
bool isReadableForm(HTTPServerRequest req) @trusted {
  try {
    cast(void) req.files.length;
    return true;
  } catch (Exception)
    return false;
}

/// The text of the uploaded "file"; throws invalid without one.
string uploadedText(HTTPServerRequest req, out string fileName) @trusted {
  import std.file : read;
  import std.utf : validate;

  auto part = isReadableForm(req) ? "file" in req.files : null;
  if (part is null || part.filename.name.length == 0)
    throw CustomDomainException.invalid("error.fileMissing");
  fileName = part.filename.name;
  auto text = cast(string) read(part.tempPath.toString);
  try
    validate(text);
  catch (Exception)
    throw CustomDomainException.invalid("error.importFormat");
  return text;
}

/// The download folder of the current user (xdg-user-dirs).
string downloadFolder() @trusted {
  import std.file : exists, readText;
  import std.path : buildPath, expandTilde;
  import std.process : environment;

  auto config = buildPath(environment.get("XDG_CONFIG_HOME", expandTilde("~/.config")), "user-dirs.dirs");
  if (exists(config))
    foreach (line; readText(config).splitter('\n'))
      if (line.startsWith("XDG_DOWNLOAD_DIR="))
        return line["XDG_DOWNLOAD_DIR=".length .. $].strip.strip(`"`).replace("$HOME", expandTilde("~"));
  return expandTilde("~/Downloads");
}

class WebDataController : WebConsoleController {
  this(ODataEngine engine, CustomDomainPorts ports, CustomDomainConfig config, SecuritySetup security) {
    super(engine, ports, config, security);
  }

  override void registerRoutes(URLRouter router) {
    router.get(base ~ "/data", &data);
    router.get(base ~ "/data/export", &exportDownload);
    router.get(base ~ "/data/backup", &backupDownload);
    if (security.desktop !is null) {
      router.post(base ~ "/data/save/export", &exportSave);
      router.post(base ~ "/data/save/backup", &backupSave);
    }
    router.post(base ~ "/data/import", &importUpload);
    router.post(base ~ "/data/restore", &restoreUpload);
    super.registerRoutes(router); // ends with the pattern for unknown pages
  }

  void data(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, readScope))
      return;
    showData(res, page, null);
  }

  protected void showData(HTTPServerResponse res, WebPage page, string[] problems) @trusted {
    page.title = page.t("nav.data");
    page.active = "data";
    page.help = "help.data";
    OptionView[] resources;
    foreach (r; exchangedResources)
      resources ~= OptionView(r, page.t("nav." ~ navigationKey(r)));
    auto maxBytes = config.maxUploadBytes;
    res.render!("data.dt", page, resources, problems, maxBytes);
  }

  /// "tls-configurations" → "tls"
  protected static string navigationKey(string resource) {
    foreach (r; restResources)
      if (r[0] == resource)
        foreach (u; uiResources)
          if (u.set == r[1])
            return u.key;
    return resource;
  }

  // ── files ─────────────────────────────────────────────────────────────

  protected DataFile wantedExport(WebPage page, string resource, string format) {
    return exportFile(ports.exchange, page.tenantId, resource, format, page.caller);
  }

  protected DataFile wantedBackup(WebPage page, string scope_) {
    return backupFile(ports.backups, page.tenantId, scope_ == "service", page.caller);
  }

  void exportDownload(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page !is null)
      download(req, res, page, () => wantedExport(page, req.query.get("resource", ""), req.query.get("format", "")));
  }

  void backupDownload(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page !is null)
      download(req, res, page, () => wantedBackup(page, req.query.get("scope", "")));
  }

  protected void download(HTTPServerRequest req, HTTPServerResponse res, WebPage page, scope DataFile delegate() @safe make) {
    DataFile f;
    int status;
    auto refused = attempt(page, status, () { f = make(); });
    if (refused.length)
      return back(req, res, base ~ "/data", "danger", refused);
    writeDownload(res, f);
  }

  void exportSave(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, readScope);
    if (page !is null)
      save(req, res, page, () @trusted => wantedExport(page, req.form.get("resource", ""), req.form.get("format", "")));
  }

  void backupSave(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOfChange(req, res, adminScope);
    if (page !is null)
      save(req, res, page, () => wantedBackup(page, ""));
  }

  /// The window of the desktop has no downloads.
  protected void save(HTTPServerRequest req, HTTPServerResponse res, WebPage page, scope DataFile delegate() @safe make) {
    import std.path : buildPath;

    string path;
    int status;
    auto refused = attempt(page, status, () {
      auto f = make();
      path = buildPath(downloadFolder, f.name);
      writePrivateFile(path, f.content);
    });
    back(req, res, base ~ "/data", refused.length ? "danger" : "success", refused.length ? refused : page.t("data.saved", path));
  }

  void importUpload(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, writeScope);
    if (page is null)
      return;
    ImportResult r;
    int status = 200;
    auto refused = attempt(page, status, () @trusted {
      string name;
      auto text = uploadedText(req, name);
      auto format = formatOfFile(name);
      r = ports.exchange.importData(page.tenantId, req.form.get("resource", ""), format, text,
        req.form.get("overwrite", "") == "on", page.caller);
    });
    if (refused.length)
      return back(req, res, base ~ "/data", "danger", refused);
    auto summary = page.t("data.imported", r.created.to!string, r.updated.to!string, r.skipped.to!string, r.problems.length.to!string);
    if (r.problems.length == 0)
      return back(req, res, base ~ "/data", "success", summary);
    page.flashKind = "warning";
    page.flash = summary;
    enum most = 100;
    auto problems = r.problems[0 .. min(most, $)].map!(p => page.t("nav." ~ navigationKey(p.resource)) ~ ", " ~ page.t("data.row") ~ " "
        ~ p.row.to!string ~ ": " ~ p.reason.localized(page.lang)).array;
    showData(res, page, problems ~ (r.problems.length > most ? ["…"] : null));
  }

  void restoreUpload(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, adminScope);
    if (page is null)
      return;
    RestoreResult r;
    int status;
    auto refused = attempt(page, status, () @trusted {
      string name;
      r = ports.backups.restore(page.tenantId, uploadedText(req, name), page.caller);
    });
    back(req, res, base ~ "/data", refused.length ? "danger" : "success", refused.length ? refused : page.t("data.restored",
        r.records.to!string, isoTimeText(r.createdAt)));
  }
}

///
unittest {
  import std.file : getAttributes, readText, remove, tempDir;
  import std.path : buildPath;

  auto path = buildPath(tempDir, "uim-cd-" ~ randomToken(8) ~ ".txt");
  writePrivateFile(path, "x");
  scope (exit)
    remove(path);
  assert(readText(path) == "x" && (getAttributes(path) & 63) == 0);
  assert(WebDataController.navigationKey("tls-configurations") == "tls" && exchangedResources.all!(r => hasMessage("nav."
      ~ WebDataController.navigationKey(r))));
}
