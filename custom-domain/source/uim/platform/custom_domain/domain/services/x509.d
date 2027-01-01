/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Reads the attributes of an X.509 certificate from its PEM text: subject,
/// issuer, serial number, validity and the SHA-256 fingerprint. A minimal,
/// bounds-checked DER reader; signatures and trust chains are not verified.
module uim.platform.custom_domain.domain.services.x509;

import std.base64 : Base64, Base64Exception;
import std.digest : LetterCase, toHexString;
import std.digest.sha : sha256Of;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct CertificateInfo {
  string subject;
  string issuer;
  string serialNumber; /// hexadecimal
  string fingerprint; /// SHA-256, "AB:CD:…"
  long validFrom; /// std time
  long validTo;
}

/// The bytes of the first PEM block with the label; throws invalid.
ubyte[] pemBlock(string pem, string label, string field) {
  auto begin = "-----BEGIN " ~ label ~ "-----";
  auto end = "-----END " ~ label ~ "-----";
  auto a = pem.indexOf(begin);
  auto b = a < 0 ? -1 : pem.indexOf(end, a);
  if (b < 0 || pem.length > 256 * 1024)
    throw CustomDomainException.invalid("error.pem", "@field." ~ field, label);
  auto text = pem[a + begin.length .. b].filter!(c => c != '\n' && c != '\r' && c != ' ' && c != '\t').to!string;
  try
    return Base64.decode(text);
  catch (Base64Exception)
    throw CustomDomainException.invalid("error.pem", "@field." ~ field, label);
}

/// One DER element (tag, content) and the bytes after it.
private struct Der {
  ubyte tag;
  const(ubyte)[] content;

  static Der next(ref const(ubyte)[] data) {
    enforce(data.length >= 2, "truncated DER");
    Der e;
    e.tag = data[0];
    size_t length = data[1], offset = 2;
    if (length & 0x80) {
      auto n = length & 0x7f;
      enforce(n >= 1 && n <= 4 && data.length >= 2 + n, "bad DER length");
      length = 0;
      foreach (b; data[2 .. 2 + n])
        length = length << 8 | b;
      offset += n;
    }
    enforce(data.length - offset >= length, "truncated DER");
    e.content = data[offset .. offset + length];
    data = data[offset + length .. $];
    return e;
  }

  static Der expect(ref const(ubyte)[] data, ubyte tag) {
    auto e = next(data);
    enforce(e.tag == tag, "unexpected DER tag");
    return e;
  }
}

private enum ubyte sequence = 0x30, set = 0x31, integer = 0x02, oid = 0x06;

/// Name → "CN=…, O=…" (the common attribute types; others by their number).
private string nameOf(const(ubyte)[] data) {
  string[] parts;
  while (data.length) {
    auto rdn = Der.expect(data, set).content;
    while (rdn.length) {
      auto pair = Der.expect(rdn, sequence).content;
      auto type = Der.expect(pair, oid).content;
      auto value = Der.next(pair);
      string key = "?";
      if (type.length == 3 && type[0] == 0x55 && type[1] == 0x04) {
        switch (type[2]) {
        case 3: key = "CN"; break;
        case 6: key = "C"; break;
        case 7: key = "L"; break;
        case 8: key = "ST"; break;
        case 10: key = "O"; break;
        case 11: key = "OU"; break;
        default: key = "2.5.4." ~ type[2].to!string;
        }
      } else if (type.length == 10 && type[$ - 1] == 0x19)
        key = "DC";
      else if (type.length == 9 && type[$ - 1] == 0x01)
        key = "emailAddress";
      string text;
      foreach (b; value.content) // control characters never reach the UI
        text ~= b >= 0x20 && b != 0x7f ? cast(char) b : '?';
      import std.utf : UTFException, validate;

      try
        validate(text);
      catch (UTFException)
        text = text.map!(c => c < 0x80 ? cast(char) c : '?').to!string;
      parts ~= key ~ "=" ~ text;
    }
  }
  return parts.join(", ");
}

/// UTCTime "YYMMDDhhmmssZ" or GeneralizedTime "YYYYMMDDhhmmssZ" → std time.
private long timeOf(const Der e) {
  auto t = e.content.map!(b => cast(char) b).to!string;
  if (e.tag == 0x17)
    t = (t.length > 1 && t[0 .. 2].to!int < 50 ? "20" : "19") ~ t;
  else
    enforce(e.tag == 0x18, "unexpected DER time");
  enforce(t.length == 15 && t[$ - 1] == 'Z', "bad DER time");
  auto d = DateTime(t[0 .. 4].to!int, t[4 .. 6].to!int, t[6 .. 8].to!int, t[8 .. 10].to!int, t[10 .. 12].to!int,
    t[12 .. 14].to!int);
  return (() @trusted => SysTime(d, UTC()).stdTime)();
}

/// The first certificate of a PEM chain; throws invalid. Private keys are refused.
CertificateInfo readCertificate(string pem, string field) {
  if (pem.canFind("PRIVATE KEY"))
    throw CustomDomainException.invalid("error.privateKeyPem");
  const(ubyte)[] der = pemBlock(pem, "CERTIFICATE", field);
  CertificateInfo info;
  try {
    info.fingerprint = sha256Of(der)[].map!(b => format("%02X", b)).join(":");
    auto rest = der;
    auto certificate = Der.expect(rest, sequence).content;
    auto tbs = Der.expect(certificate, sequence).content;
    if (tbs.length && tbs[0] == 0xa0)
      Der.next(tbs); // version
    info.serialNumber = Der.expect(tbs, integer).content.map!(b => format("%02x", b)).join;
    Der.expect(tbs, sequence); // signature algorithm
    info.issuer = nameOf(Der.expect(tbs, sequence).content);
    auto validity = Der.expect(tbs, sequence).content;
    info.validFrom = timeOf(Der.next(validity));
    info.validTo = timeOf(Der.next(validity));
    info.subject = nameOf(Der.expect(tbs, sequence).content);
  } catch (CustomDomainException e)
    throw e;
  catch (Exception)
    throw CustomDomainException.invalid("error.pem", "@field." ~ field, "CERTIFICATE");
  if (info.subject.length == 0)
    info.subject = info.fingerprint;
  return info;
}

///
unittest {
  auto c = readCertificate(demoCertificatePem, "certificatePem");
  assert(c.subject == "CN=demo.example.com, O=UIM Demo" && c.issuer == c.subject, c.subject);
  assert(c.validFrom < c.validTo && c.fingerprint.length == 95);
  assert(failsWith(CustomDomainErrorKind.invalid, () { readCertificate("no pem", "certificatePem"); }));
  auto broken = "-----BEGIN CERTIFICATE-----\nMIIBszCCAVmg\n-----END CERTIFICATE-----";
  assert(failsWith(CustomDomainErrorKind.invalid, () { readCertificate(broken, "certificatePem"); }));
  auto secret = demoCertificatePem ~ "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----";
  assert(failsWith(CustomDomainErrorKind.invalid, () { readCertificate(secret, "certificatePem"); }));
}

/// A self-signed certificate for the demo content and the tests (its key was discarded).
enum string demoCertificatePem = `-----BEGIN CERTIFICATE-----
MIIBsDCCAVegAwIBAgIUR7E2rubI0THisRJx8ZZPdut/cjowCgYIKoZIzj0EAwIw
LjEZMBcGA1UEAwwQZGVtby5leGFtcGxlLmNvbTERMA8GA1UECgwIVUlNIERlbW8w
HhcNMjcwMTAxMDc0ODUwWhcNMzYxMjI5MDc0ODUwWjAuMRkwFwYDVQQDDBBkZW1v
LmV4YW1wbGUuY29tMREwDwYDVQQKDAhVSU0gRGVtbzBZMBMGByqGSM49AgEGCCqG
SM49AwEHA0IABFj66UNI2ycMj2QtLCCzLYvh+0ieG0/2Ys2gH3GimTlJrYg/fCd8
z78Aki24zciKNJSaXXofycnoOAJJkIjLiNOjUzBRMB0GA1UdDgQWBBTjs98Is3xW
jxd9M+pBs4wZ+sBx1TAfBgNVHSMEGDAWgBTjs98Is3xWjxd9M+pBs4wZ+sBx1TAP
BgNVHRMBAf8EBTADAQH/MAoGCCqGSM49BAMCA0cAMEQCIH6vLQcJ6NzoscgqMjyo
7jWT1wJcgd3HlWEESfjXfZF9AiAVNlNJKbWGpoPbkG1TAewts0r3ucb9T2uvhgK8
qMclcA==
-----END CERTIFICATE-----
`;
