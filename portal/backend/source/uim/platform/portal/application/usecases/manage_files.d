/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.application.usecases.manage_files;

import std.algorithm : filter, sort, startsWith;
import std.array : array;
import std.digest : toHexString, LetterCase;
import std.digest.sha : sha256Of;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application.dtos;

@safe:

class ManageFiles : IManageFiles {
  private IFileRepository files;
  private IBlobStorage blobs;
  private ulong maxUploadBytes;

  this(IFileRepository files, IBlobStorage blobs, ulong maxUploadBytes) {
    this.files = files;
    this.blobs = blobs;
    this.maxUploadBytes = maxUploadBytes;
  }

  StoredFile[] list(in Principal who, string folder = null) {
    who.require(Right.filesRead);
    auto all = files.all;
    StoredFile[] result;
    if (folder.length) {
      auto f = normalizeFolder(folder);
      result = all.filter!(x => x.folder == f || x.folder.startsWith(f ~ "/")).array;
    }
    else
      result = all;
    result.sort!((a, b) => a.uploadedAt > b.uploadedAt);
    return result;
  }

  StoredFile get(in Principal who, FileId id) {
    who.require(Right.filesRead);
    return load(id);
  }

  StoredFile upload(in Principal who, FileUpload upload) {
    who.require(Right.filesWrite);
    auto name = sanitizeFileName(upload.name);
    validate(name.length > 0, "a file name is required", "error.fileName");
    validate(upload.content.length > 0, "the file is empty", "error.fileEmpty");
    validate(upload.content.length <= maxUploadBytes, "the file is too large", "error.fileTooLarge");

    StoredFile f;
    f.id = FileId(newId());
    f.name = name;
    f.folder = normalizeFolder(upload.folder);
    f.contentType = sanitizeContentType(upload.contentType);
    f.size = upload.content.length;
    f.sha256 = sha256Of(upload.content).toHexString!(LetterCase.lower).idup;
    f.ownerId = who.id;
    f.ownerName = who.displayName;
    f.uploadedAt = nowStdTime;
    f.storageKey = f.id.value;
    blobs.put(f.storageKey, upload.content);
    try
      files.save(f);
    catch (Exception e) {
      blobs.remove(f.storageKey);
      throw e;
    }
    return f;
  }

  StoredFile download(in Principal who, FileId id, out ubyte[] content) {
    who.require(Right.filesRead);
    auto f = load(id);
    content = blobs.get(f.storageKey);
    return f;
  }

  void remove(in Principal who, FileId id) {
    who.require(Right.filesDelete);
    auto f = load(id);
    files.remove(id);
    blobs.remove(f.storageKey);
  }

  FileStorageStats stats(in Principal who) {
    who.require(Right.filesRead);
    ulong bytes;
    auto all = files.all;
    foreach (f; all)
      bytes += f.size;
    return FileStorageStats(all.length, bytes, maxUploadBytes);
  }

  private StoredFile load(FileId id) {
    StoredFile f;
    if (!files.tryGet(id, f))
      throw new NotFoundException("file " ~ id.value ~ " not found");
    return f;
  }
}

/// "type/subtype" of safe characters, else application/octet-stream.
private string sanitizeContentType(string ct) pure {
  import std.algorithm : all, canFind, count;
  import std.ascii : isAlphaNum;
  import std.string : indexOf, strip, toLower;

  auto i = ct.indexOf(';');
  if (i >= 0)
    ct = ct[0 .. i];
  ct = ct.strip.toLower;
  if (ct.count('/') == 1 && ct.length <= 100 && ct.all!(c => c.isAlphaNum || "/+-.".canFind(c)))
    return ct;
  return "application/octet-stream";
}
