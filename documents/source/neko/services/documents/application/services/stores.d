/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The driven ports used by the document management use cases.
module neko.services.documents.application.services.stores;

import neko.services.documents.ports;

@safe:

struct Stores {
  IRepositoryRepository repositories;
  IFolderRepository folders;
  IDocumentRepository documents;
  IDocumentVersionRepository versions;
  IShareRepository shares;
  IPermissionRepository permissions;
  IFavoriteRepository favorites;
  IContentStore content;
}
