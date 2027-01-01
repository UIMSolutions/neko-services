/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The editable attributes of the custom domain resources (see dtos.inputs).
module uim.platform.custom_domain.application.dtos.domains;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct CustomDomainInput {
  string domainName;
  string environment;
  string organizationId;
  string spaceId;
  string tlsConfigurationId;
  bool isShared;
  string sharedWithOrgs;
  bool clientAuthEnabled;
}

struct PrivateKeyInput {
  string subject;
  string[] domains;
  string algorithm;
  string status;
  string csrPem;
  string publicKeyFingerprint;
  bool managed; /// generate the key pair and keep the private key; only when it is created
}

struct CertificateInput {
  string name;
  string keyId;
  string type;
  string certificatePem;
}

struct TlsConfigurationInput {
  string name;
  string description;
  string minProtocolVersion;
  string maxProtocolVersion;
  string[] cipherSuites;
  bool http2Enabled = true;
  bool hstsEnabled;
  long hstsMaxAge = 31_536_000;
  bool hstsIncludeSubDomains;
}

struct DomainMappingInput {
  string customDomainId;
  string standardRoute;
  string customRoute;
  string mappingType;
  string status;
  string applicationName;
  string organizationId;
  string spaceId;
}

struct TrustedCertificateInput {
  string customDomainId;
  string certificatePem;
  string authMode;
  string status;
}

struct DnsRecordInput {
  string customDomainId;
  string recordType;
  string hostname;
  string value;
  long ttl = 3600;
  string validationStatus;
}
