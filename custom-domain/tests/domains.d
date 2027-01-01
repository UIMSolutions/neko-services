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

  /// A registered key pair and a certificate signed by it, valid for ten years.
  private string certified(CustomDomainContainer c, string keyId, string[] names) {
    auto crypto = new OpenSslCryptography;
    auto pair = crypto.generateKey("CN=" ~ names[0], names, KeyAlgorithm.ecdsaP256);
    c.ports.keys.create(createCommand(t, Caller.system("ada"), keyId, PrivateKeyInput("CN=" ~ names[0], names, "ecdsaP256", "", pair.csrPem)));
    return crypto.selfSign(pair, nowStdTime(), plusDays(nowStdTime(), 3650));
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
  auto pem = certified(c, "k1", ["shop.example.com", "api.example.com"]);
  auto key = c.ports.keys.get(t, PrivateKeyId("k1"), me);
  assert(key.keySize == 256 && key.publicKeyFingerprint.length == 95 && !key.managed);
  auto cert = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("one", "k1")));
  assert(cert.status == CertificateStatus.pending);
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.activate(t, cert.id, ["shop.example.com"], me); }),
    "no chain");
  CertificateInput chain;
  chain.certificatePem = demoCertificatePem;
  assert(fails(CustomDomainErrorKind.ruleViolation, () {
      c.ports.certificates.update(updateCommand(t, me, cert.id.value, chain, "certificatePem"));
    }), "of another key pair");
  chain.certificatePem = pem;
  cert = c.ports.certificates.update(updateCommand(t, me, cert.id.value, chain, "certificatePem"));
  assert(cert.subjectDn == "CN=shop.example.com" && cert.name == "one" && cert.validTo > clock.now);
  assert(fails(CustomDomainErrorKind.notFound, () { c.ports.certificates.activate(t, cert.id, ["other.example.com"], me); }));
  auto viewer = Caller.withScopes("vic", [readScope]);
  assert(fails(CustomDomainErrorKind.forbidden, () { c.ports.certificates.activate(t, cert.id, ["shop.example.com"], viewer); }));

  c.ports.domains.activate(t, shop.id, me);
  assert(c.ports.notifications.list(t, viewer, "en").any!(n => n.kind == "withoutCertificate"));
  c.ports.certificates.activate(t, cert.id, ["shop.example.com", "api.example.com"], me);
  assert(c.ports.domains.get(t, shop.id, me).activeCertificateId == cert.id);
  assert(!c.ports.notifications.list(t, viewer, "en").any!(n => n.kind == "withoutCertificate"));

  // a second certificate takes over one domain
  auto next = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("two", "k1", "", pem)));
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

/// Key pairs of the service: generated, kept encrypted, never shown; coverage; renewal; delivery.
unittest {
  auto c = container();
  auto me = Caller.system("ada");
  auto shop = domain(c, "shop.example.com"), other = domain(c, "other.example.org");
  PrivateKeyInput i;
  i.subject = "CN=shop.example.com, O=ACME";
  i.domains = ["shop.example.com"];
  i.algorithm = "ecdsaP256";
  i.managed = true;
  assert(fails(CustomDomainErrorKind.forbidden, () {
      c.ports.keys.create(createCommand(t, Caller.withScopes("vic", [readScope]), "", i));
    }));
  auto key = c.ports.keys.create(createCommand(t, me, "", i));
  assert(key.managed && key.csrPem.startsWith("-----BEGIN CERTIFICATE REQUEST-----") && key.publicKeyFingerprint.length == 95);
  auto material = c.repositories.keyMaterial.findById(t, key.id);
  assert(!material.isNull && !material.sealedKey.canFind("PRIVATE"));
  foreach (format; [DataFormat.json, DataFormat.yaml])
    assert(!c.ports.exchange.exportData(t, "", format, me).canFind(material.sealedKey));
  PrivateKeyInput own;
  own.csrPem = new OpenSslCryptography().generateKey("CN=x", ["x.example.com"], KeyAlgorithm.ecdsaP256).csrPem;
  assert(fails(CustomDomainErrorKind.invalid, () { c.ports.keys.update(updateCommand(t, me, key.id.value, own, "csrPem")); }));

  // an authority signs the request
  auto crypto = new OpenSslCryptography;
  auto now = nowStdTime();
  auto root = crypto.generateKey("CN=Root", ["ca.example.com"], KeyAlgorithm.ecdsaP256);
  auto rootPem = crypto.selfSign(root, now, plusDays(now, 100));
  string issue(PrivateKey k) {
    return crypto.sign(k.csrPem, root.privateKeyPem, rootPem, now, plusDays(now, 90));
  }

  assert(fails(CustomDomainErrorKind.ruleViolation, () {
      c.ports.certificates.create(createCommand(t, me, "", CertificateInput("shop", key.id.value, "", rootPem ~ issue(key))));
    }), "wrong order");
  auto cert = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("shop", key.id.value, "", issue(key) ~ rootPem)));
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.activate(t, cert.id, [other.domainName], me); }), "names");
  c.ports.certificates.activate(t, cert.id, [shop.domainName], me);
  assert(c.ports.delivery.bundles(t, me).length == 0, "the domain is not active yet");
  c.ports.domains.activate(t, shop.id, me);

  auto next = c.ports.certificates.renew(t, cert.id, me);
  assert(next.id != cert.id && next.keyId != key.id && next.status == CertificateStatus.pending && next.name == "shop");
  assert(c.ports.domains.get(t, shop.id, me).activeCertificateId == cert.id, "in use until the successor is activated");
  auto nextKey = c.ports.keys.get(t, next.keyId, me);
  assert(nextKey.domains == key.domains && nextKey.publicKeyFingerprint != key.publicKeyFingerprint);

  // client authorities go with the certificate
  CustomDomainInput d;
  d.clientAuthEnabled = true;
  c.ports.domains.update(updateCommand(t, me, shop.id.value, d, "clientAuthEnabled"));
  c.ports.trustedCertificates.create(createCommand(t, me, "", TrustedCertificateInput(shop.id.value, demoCertificatePem)));
  assert(fails(CustomDomainErrorKind.forbidden, () { c.ports.delivery.bundles(t, Caller.withScopes("max", [readScope, writeScope])); }));
  auto bundles = c.ports.delivery.bundles(t, me);
  assert(bundles.length == 1 && bundles[0].domainName == "shop.example.com" && bundles[0].privateKeyPem.canFind("BEGIN PRIVATE KEY"));
  assert(bundles[0].clientCaPem.canFind("BEGIN CERTIFICATE") && crypto.inspectChain(bundles[0].certificatePem).length == 2);

  // the private key ends with the key pair
  c.ports.certificates.remove(t, next.id, me);
  c.ports.keys.remove(t, nextKey.id, me);
  assert(!c.repositories.keyMaterial.existsById(t, nextKey.id) && c.repositories.keyMaterial.existsById(t, key.id));

  // the backup holds the encrypted key and brings it back
  auto backup = c.ports.backups.create(t, false, me);
  assert(!backup.canFind("BEGIN PRIVATE KEY"));
  c.repositories.keyMaterial.removeById(t, key.id);
  c.ports.backups.restore(t, backup, me);
  assert(c.ports.delivery.bundles(t, me)[0].privateKeyPem == bundles[0].privateKeyPem);

  // key pairs of others cannot be renewed here
  auto pem = certified(c, "own", ["other.example.org"]);
  auto foreign = c.ports.certificates.create(createCommand(t, me, "", CertificateInput("other", "own", "", pem)));
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.certificates.renew(t, foreign.id, me); }));
}

/// Without a secret no private key is kept; the secret is checked.
unittest {
  import std.exception : collectExceptionMsg;

  Json[string] o = ["storage": Json("file"), "authMode": Json("open")];
  auto c = new CustomDomainContainer(loadCustomDomainConfig(o, "/nonexistent"), new MemoryDocumentStore);
  c.audit.log = false;
  PrivateKeyInput i;
  i.subject = "CN=a";
  i.domains = ["a.example.com"];
  i.managed = true;
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.keys.create(createCommand(t, Caller.system("ada"), "", i)); }));
  assert(c.ports.keys.list(t, Caller.system("ada")).length == 0);
  o["keySecret"] = "short";
  assert(collectExceptionMsg(loadCustomDomainConfig(o, "/nonexistent")).startsWith("CUSTOM_DOMAIN_KEY_SECRET: "));
  o["keySecret"] = "0123456789abcdef0123456789abcdef";
  assert(loadCustomDomainConfig(o, "/nonexistent").toMaskedJson()["keySecret"].get!string == "***");
}

/// DNS records are compared with the answers; silence changes nothing.
unittest {
  static class Zone : IDnsResolver {
    string[][string] records;
    bool silent;
    string[] lookup(string hostname, DnsRecordType type) {
      enforce(!silent, "no answer");
      return records.get(hostname, null);
    }
  }

  auto zone = new Zone;
  Json[string] o = ["storage": Json("memory"), "authMode": Json("open")];
  auto c = new CustomDomainContainer(loadCustomDomainConfig(o, "/nonexistent"), null, null, zone);
  c.audit.log = false;
  auto me = Caller.system("ada");
  DnsRecordInput r;
  r.customDomainId = domain(c, "example.com").id.value;
  r.hostname = "www.example.com";
  r.value = "app.example.net";
  auto id = c.ports.dnsRecords.create(createCommand(t, me, "", r)).id;
  zone.silent = true;
  assert(fails(CustomDomainErrorKind.ruleViolation, () { c.ports.dnsRecords.check(t, id, me); }));
  assert(c.ports.dnsRecords.get(t, id, me).validationStatus == DnsValidationStatus.pending);
  zone.silent = false;
  assert(c.ports.dnsRecords.check(t, id, me).validationStatus == DnsValidationStatus.failed);
  assert(c.ports.notifications.list(t, me, "en").any!(n => n.kind == "dnsFailed"));
  zone.records["www.example.com"] = ["App.example.net."];
  auto checked = c.ports.dnsRecords.check(t, id, me);
  assert(checked.validationStatus == DnsValidationStatus.validated && checked.lastValidatedAt > 0);
  assert(fails(CustomDomainErrorKind.forbidden, () { c.ports.dnsRecords.check(t, id, Caller.withScopes("vic", [readScope])); }));
}
