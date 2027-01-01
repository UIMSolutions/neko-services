/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Pages for backup, restore, export and import, and the files of projects and company MLTRs.
///
///   GET  {base}/data                                  the page
///   GET  {base}/data/export?resource=&format=         a file (Read)
///   GET  {base}/data/backup?scope=tenant|service      a file (Admin)
///   POST {base}/data/save/export | save/backup        desktop: the same as a file in the download folder
///   POST {base}/data/import                           multipart: file, resource, overwrite (Write)
///   POST {base}/data/restore                          multipart: file (Admin)
///   POST {base}/o/:key/:id/files                      multipart: file (Write)
///   POST {base}/o/:key/:id/files/:file/delete         (Write)
///   GET  {base}/o/projects/:id/content                the translated files; desktop: POST, into the download folder
module uim.platform.translation.presentation.web.data;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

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
  this(ODataEngine engine, TranslationPorts ports, TranslationConfig config, SecuritySetup security) {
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
    router.post(base ~ "/o/:key/:id/files", &uploadFile);
    router.post(base ~ "/o/:key/:id/files/:file/delete", &removeFile);
    if (security.desktop !is null)
      router.post(base ~ "/o/projects/:id/content", &contentSave);
    else
      router.get(base ~ "/o/projects/:id/content", &contentDownload);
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

  /// "glossaries" → "glossary"
  protected static string navigationKey(string resource) {
    foreach (r; resourceInfos)
      if (r.path == resource)
        foreach (u; uiResources)
          if (u.set == r.entitySet)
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

  protected void download(HTTPServerRequest req, HTTPServerResponse res, WebPage page, scope DataFile delegate() @safe make,
    string origin = "") {
    DataFile f;
    int status;
    auto refused = attempt(page, status, () { f = make(); });
    if (refused.length)
      return back(req, res, origin.length ? origin : base ~ "/data", "danger", refused);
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
  protected void save(HTTPServerRequest req, HTTPServerResponse res, WebPage page, scope DataFile delegate() @safe make,
    string origin = "") {
    import std.path : buildPath;

    string path;
    int status;
    auto refused = attempt(page, status, () {
      auto f = make();
      path = buildPath(downloadFolder, f.name);
      writePrivateFile(path, f.content);
    });
    back(req, res, origin.length ? origin : base ~ "/data", refused.length ? "danger" : "success", refused.length ? refused : page.t("data.saved", path));
  }

  // ── files of projects and company MLTRs ───────────────────────────────

  void uploadFile(HTTPServerRequest req, HTTPServerResponse res) {
    changeFiles(req, res, (WebPage page, string key, string id) {
      auto f = uploadedFile(req);
      if (key == "projects") {
        UploadFile u = {tenantId: page.tenantId, caller: page.caller, projectId: id, name: f.name, data: f.data};
        ports.files.upload(u);
      } else {
        string name;
        auto text = uploadedText(req, name);
        ports.mltrs.addFile(page.tenantId, CompanyMltrId(id), name, "", text, page.caller);
      }
    });
  }

  void removeFile(HTTPServerRequest req, HTTPServerResponse res) {
    changeFiles(req, res, (WebPage page, string key, string id) {
      auto file = req.params["file"];
      if (key == "projects")
        ports.files.remove(page.tenantId, TranslationProjectId(id), ProjectFileId(file), page.caller);
      else
        ports.mltrs.removeFile(page.tenantId, CompanyMltrId(id), MltrFileId(file), page.caller);
    });
  }

  protected void changeFiles(HTTPServerRequest req, HTTPServerResponse res, scope void delegate(WebPage, string, string) @safe change) {
    auto page = pageOfChange(req, res, writeScope);
    if (page is null)
      return;
    auto key = req.params["key"], id = req.params["id"];
    if (key != "projects" && key != "mltrs")
      return problem(res, page, 404, "ui.noPage");
    int status;
    auto refused = attempt(page, status, () { change(page, key, id); });
    back(req, res, page.objectUrl(key, id), refused.length ? "danger" : "success", refused.length ? refused : page.t("ui.saved"));
  }

  protected DataFile wantedContent(WebPage page, string id) {
    return translationsZip(ports.files, ports.projects.get(page.tenantId, TranslationProjectId(id), page.caller), ProjectFileId.init, null,
      page.caller);
  }

  void contentDownload(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    auto id = req.params["id"];
    if (page !is null)
      download(req, res, page, () => wantedContent(page, id), page.objectUrl("projects", id));
  }

  void contentSave(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOfChange(req, res, readScope);
    auto id = req.params["id"];
    if (page !is null)
      save(req, res, page, () => wantedContent(page, id), page.objectUrl("projects", id));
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

  auto path = buildPath(tempDir, "uim-translation-" ~ randomToken(8) ~ ".txt");
  writePrivateFile(path, "x");
  scope (exit)
    remove(path);
  assert(readText(path) == "x" && (getAttributes(path) & 63) == 0);
  assert(WebDataController.navigationKey("glossaries") == "glossary" && exchangedResources.all!(r => hasMessage("nav."
      ~ WebDataController.navigationKey(r))));
}
