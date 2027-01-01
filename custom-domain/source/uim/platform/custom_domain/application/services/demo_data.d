/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Demo content for an empty tenant.
module uim.platform.custom_domain.application.services.demo_data;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class DemoDataService : IDemoData {
  protected CustomDomainPorts ports;
  protected ICryptography cryptography;
  protected IClock clock;

  this(CustomDomainPorts ports, ICryptography cryptography, IClock clock) {
    this.ports = ports;
    this.cryptography = cryptography;
    this.clock = clock;
  }

  DemoDataResult seed(TenantId t, const Caller caller) {
    return seedDemoData(ports, cryptography, clock.now, t, caller);
  }
}

DemoDataResult seedDemoData(CustomDomainPorts ports, ICryptography cryptography, long now, TenantId t, const Caller who) {
  auto caller = Caller(who.user, who.scopes.dup, who.trusted);
  caller.require(writeScope);
  if (ports.domains.list(t, caller).length || ports.certificates.list(t, caller).length || ports.keys.list(t, caller).length
    || ports.tlsConfigurations.list(t, caller).length)
    throw CustomDomainException.ruleViolation("rule.demoNotEmpty", t.value);

  auto tls = ports.tlsConfigurations.create(createCommand(t, caller, "", TlsConfigurationInput("Modern (TLS 1.2+)",
      "TLS 1.2 and 1.3, HTTP/2, HSTS for one year", "tls1_2", "tls1_3", ["TLS_AES_256_GCM_SHA384",
      "TLS_CHACHA20_POLY1305_SHA256"], true, true)));
  // demo host names are registered once: other tenants get their own
  auto base = t.value.toLower.map!(c => c == '.' || c == '_' ? '-' : c).to!string.strip("-") ~ ".example.com";
  CustomDomainInput d;
  d.environment = "cloudFoundry";
  d.tlsConfigurationId = tls.id.value;
  d.domainName = "shop." ~ base;
  auto shop = ports.domains.create(createCommand(t, caller, "", d));
  d.domainName = "api." ~ base;
  auto api = ports.domains.create(createCommand(t, caller, "", d));

  // signed by itself; the private key ends with this function
  auto pair = cryptography.generateKey("CN=demo.example.com, O=UIM Demo", [shop.domainName], KeyAlgorithm.ecdsaP256);
  auto key = ports.keys.create(createCommand(t, caller, "", PrivateKeyInput("CN=demo.example.com, O=UIM Demo",
      [shop.domainName], "ecdsaP256", "", pair.csrPem)));
  auto certificate = ports.certificates.create(createCommand(t, caller, "", CertificateInput("Demo certificate",
      key.id.value, "standard", cryptography.selfSign(pair, now, plusDays(now, 365)))));
  ports.certificates.activate(t, certificate.id, [shop.domainName], caller);
  ports.domains.activate(t, shop.id, caller);

  DomainMappingInput m;
  m.customDomainId = shop.id.value;
  m.standardRoute = "shop.cfapps.eu10.hana.ondemand.com";
  m.customRoute = shop.domainName;
  m.applicationName = "shop-ui";
  ports.mappings.create(createCommand(t, caller, "", m));
  DnsRecordInput r;
  r.customDomainId = shop.id.value;
  r.hostname = shop.domainName;
  r.value = "cfapps.eu10.hana.ondemand.com";
  r.recordType = "cnameRecord";
  r.validationStatus = "validated";
  ports.dnsRecords.create(createCommand(t, caller, "", r));
  r.customDomainId = api.id.value;
  r.hostname = api.domainName;
  r.validationStatus = "pending";
  ports.dnsRecords.create(createCommand(t, caller, "", r));
  return DemoDataResult(2, 1, 1, 2);
}
