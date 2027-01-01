/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Flows of the custom domain resources: the certificate lifecycle, route
/// mappings, DNS records, references and the key figures.
module tests.domains;

import uim.platform.custom_domain;

@safe:

version (unittest) {
  private alias T = TenantId;
  private enum t = T("default");

  private CustomDomainContainer container(ManualClock clock = null) {
    Json[string] o;
    o["storage"] = "memory";
    o["authMode"] = "open";
    auto c = new CustomDomainContainer(loadCustomDomainConfig(o, "/nonexistent"), null, clock);
    c.audit.log = false;
    return c;
  }

  private bool fails(CustomDomainErrorKind kind, scope void delegate() @safe dg) {
    return failsWith(kind, dg);
  }

  private CustomDomain domain(CustomDomainContainer c, string name) {
    CustomDomainInput i;
    i.domainName = name;
    return c.ports.domains.create(createCommand(t, Caller.system, "", i));
  }
}

/// Certificates: chain, activation, replacement, expiry, references.
unittest {
  auto clock = new ManualClock(nowStdTime());
  auto c = container(clock);
  auto me = Caller.system("ada");
  auto shop = domain(c, "shop.example.com"), api = domain(c, "api.example.com");
  assert(fails(CustomDomainErrorKind.conflict, () { domain(c, "SHOP.example.com"); }));
  auto key = c.ports.keys.create(createCommand(t, me, "k1", PrivateKeyInput("CN=shop", ["shop.example.com"], "rsa4096")));
  assert(key.keySize == 4096);
  auto cert = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("one", "k1")));
  assert(cert.status == CertificateStatus.pending);
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.activate(t, cert.id, ["shop.example.com"], me); }),
    "no chain");
  CertificateInput chain;
  chain.certificatePem = demoCertificatePem;
  cert = c.ports.certificates.update(updateCommand(t, me, cert.id.value, chain, "certificatePem"));
  assert(cert.subjectDn.canFind("demo.example.com") && cert.name == "one" && cert.validTo > clock.now);
  assert(fails(CustomDomainErrorKind.notFound, () { c.ports.certificates.activate(t, cert.id, ["other.example.com"], me); }));
  auto viewer = Caller.withScopes("vic", [readScope]);
  assert(fails(CustomDomainErrorKind.forbidden, () { c.ports.certificates.activate(t, cert.id, ["shop.example.com"], viewer); }));

  c.ports.domains.activate(t, shop.id, me);
  assert(c.ports.notifications.list(t, viewer, "en").any!(n => n.kind == "withoutCertificate"));
  c.ports.certificates.activate(t, cert.id, ["shop.example.com", "api.example.com"], me);
  assert(c.ports.domains.get(t, shop.id, me).activeCertificateId == cert.id);
  assert(!c.ports.notifications.list(t, viewer, "en").any!(n => n.kind == "withoutCertificate"));

  // a second certificate takes over one domain
  auto next = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("two", "k1", "", demoCertificatePem)));
  c.ports.certificates.activate(t, next.id, ["api.example.com"], me);
  assert(c.ports.certificates.get(t, cert.id, me).activatedDomains == ["shop.example.com"]);
  assert(c.ports.domains.get(t, api.id, me).activeCertificateId == next.id);

  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.keys.remove(t, key.id, me); }), "used by certificates");
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.remove(t, cert.id, me); }), "active");

  // expiry: warning, then expired
  assert(c.ports.statistics.compute(t).expiringCertificates == 0);
  clock.advance((cert.validTo - clock.now) / hnsecsPerSecondL - 5 * 86_400);
  auto notes = c.ports.notifications.list(t, viewer, "en");
  assert(notes[0].kind == "certificateExpiring" && notes[0].priority == NotificationPriority.high);
  assert(c.ports.statistics.compute(t).expiringCertificates == 2);
  clock.advance(6 * 86_400);
  assert(c.ports.notifications.list(t, viewer, "de")[0].title.canFind("Abgelaufen"));
  auto s = c.ports.statistics.compute(t);
  assert(s.expiredCertificates == 2 && s.activeCertificates == 0 && s.overallHealth == HealthStatus.critical);
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.activate(t, cert.id, ["shop.example.com"], me); }));

  c.ports.certificates.deactivate(t, cert.id, me);
  assert(c.ports.domains.get(t, shop.id, me).activeCertificateId.isNull);
  c.ports.certificates.remove(t, cert.id, me);
}

/// Mappings and DNS records: routes inside of the domain, unique routes, cascades.
unittest {
  auto c = container();
  auto me = Caller.system("ada");
  auto shop = domain(c, "example.com");
  DomainMappingInput m;
  m.customDomainId = shop.id.value;
  m.standardRoute = "app.cfapps.example.net";
  m.customRoute = "www.example.com/shop";
  auto mapping = c.ports.mappings.create(createCommand(t, me, "", m));
  assert(fails(CustomDomainErrorKind.conflict, () { c.ports.mappings.create(createCommand(t, me, "", m)); }));
  m.customRoute = "www.example.org";
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.mappings.create(createCommand(t, me, "", m)); }));

  DnsRecordInput r;
  r.customDomainId = shop.id.value;
  r.hostname = "www.example.com";
  r.value = "app.cfapps.example.net";
  r.validationStatus = "validated";
  auto record = c.ports.dnsRecords.create(createCommand(t, me, "", r));
  assert(record.lastValidatedAt > 0);
  r.value = "other.example.net";
  record = c.ports.dnsRecords.update(updateCommand(t, me, record.id.value, r, "value"));
  assert(record.validationStatus == DnsValidationStatus.pending, "a changed record is validated again");

  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.domains.remove(t, shop.id, me); }), "mapped");
  c.ports.mappings.remove(t, mapping.id, me);
  c.ports.domains.remove(t, shop.id, me);
  assert(c.ports.dnsRecords.list(t, me).length == 0, "DNS records go with the domain");
}

/// TLS configurations: defaults, references, warnings.
unittest {
  auto c = container();
  auto me = Caller.system("ada");
  TlsConfigurationInput i;
  i.name = "old";
  i.minProtocolVersion = "tls1_0";
  auto tls = c.ports.tlsConfigurations.create(createCommand(t, me, "", i));
  assert(c.ports.notifications.list(t, me, "en").any!(n => n.kind == "weakTls"));
  CustomDomainInput d;
  d.domainName = "a.example.com";
  d.tlsConfigurationId = tls.id.value;
  c.ports.domains.create(createCommand(t, me, "", d));
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.tlsConfigurations.remove(t, tls.id, me); }));
  d.domainName = "b.example.com";
  d.tlsConfigurationId = "ghost";
  assert(fails(CustomDomainErrorKind.notFound, () { c.ports.domains.create(createCommand(t, me, "", d)); }));
}
