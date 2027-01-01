/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A small DNS client (RFC 1035): one question over UDP, again over TCP if the answer was cut.
/// It asks a recursive server: the configured one, or those of /etc/resolv.conf.
module uim.platform.custom_domain.infrastructure.clients.dns;

import core.time : seconds;
import std.bitmanip : bigEndianToNative, nativeToBigEndian;
import std.socket : Internet6Address, InternetAddress, parseAddress;
import vibe.core.net : anyAddress, connectTCP, listenUDP, NetworkAddress, resolveHost;
import vibe.core.stream : IOMode;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private enum Duration answerTime = 3.seconds;
private enum size_t maxServers = 3;

struct ServerAddress {
  string ip;
  ushort port = 53;
}

/// "192.0.2.53", "192.0.2.53:5353", "2001:db8::53" or "[2001:db8::53]:53"; throws for anything else.
ServerAddress serverAddressOf(string text) @trusted {
  ServerAddress a;
  auto t = text.strip;
  if (t.startsWith("[")) {
    auto end = t.indexOf(']');
    enforce(end > 0 && (t.length == end + 1 || t[end + 1] == ':'), "bad address");
    a.ip = t[1 .. end];
    if (t.length > end + 1)
      a.port = t[end + 2 .. $].to!ushort;
  } else if (t.count(':') == 1) {
    auto parts = t.findSplit(":");
    a.ip = parts[0];
    a.port = parts[2].to!ushort;
  } else
    a.ip = t;
  enforce(a.port > 0 && (isIpv4(a.ip) || a.ip.canFind(':')), "bad address");
  parseAddress(a.ip.findSplitBefore("%")[0], a.port); // throws
  return a;
}

bool isServerAddress(string text) {
  try
    serverAddressOf(text);
  catch (Exception)
    return false;
  return true;
}

private ServerAddress[] systemServers() @trusted {
  import std.file : readText;

  ServerAddress[] servers;
  try
    foreach (line; readText("/etc/resolv.conf").lineSplitter) {
      auto words = line.split;
      if (words.length >= 2 && words[0] == "nameserver" && isServerAddress(words[1]))
        servers ~= serverAddressOf(words[1]);
    }
  catch (Exception) { // no such file
  }
  return servers.length ? servers[0 .. min($, maxServers)] : [ServerAddress("127.0.0.1")];
}

private ushort typeNumber(DnsRecordType type) pure {
  final switch (type) {
  case DnsRecordType.aRecord:
    return 1;
  case DnsRecordType.cnameRecord:
    return 5;
  case DnsRecordType.mxRecord:
    return 15;
  case DnsRecordType.txtRecord:
    return 16;
  case DnsRecordType.aaaaRecord:
    return 28;
  }
}

/// The question for the records of a type. Throws for a name that the DNS cannot hold.
ubyte[] dnsQuestion(ushort id, string hostname, DnsRecordType type) {
  auto name = hostname.strip.chomp(".");
  enforce(name.length > 0 && name.length <= 253, "not a host name: " ~ hostname);
  ubyte[] m = nativeToBigEndian(id)[] ~ cast(ubyte[])[1, 0, 0, 1, 0, 0, 0, 0, 0, 0]; // recursion desired, one question
  foreach (label; name.splitter('.')) {
    enforce(label.length > 0 && label.length <= 63, "not a host name: " ~ hostname);
    m ~= cast(ubyte) label.length;
    m ~= label.representation;
  }
  return m ~ cast(ubyte) 0 ~ nativeToBigEndian(typeNumber(type))[] ~ cast(ubyte[])[0, 1];
}

/// Reads a message with checked bounds.
private struct MessageReader {
  const(ubyte)[] message;
  size_t at;

  const(ubyte)[] take(size_t n) {
    enforce(n <= message.length - at, "cut DNS message");
    auto part = message[at .. at + n];
    at += n;
    return part;
  }

  ushort number() {
    ubyte[2] b = take(2);
    return bigEndianToNative!ushort(b);
  }

  /// A name; compressed parts point to earlier ones.
  string name() {
    string[] labels;
    size_t back, jumps;
    while (true) {
      auto length = take(1)[0];
      if ((length & 0xc0) == 0xc0) {
        auto target = (length & 0x3f) << 8 | take(1)[0];
        if (jumps++ == 0)
          back = at;
        enforce(jumps <= 32 && target < message.length, "bad DNS name");
        at = target;
        continue;
      }
      enforce((length & 0xc0) == 0, "bad DNS name");
      if (length == 0)
        break;
      labels ~= take(length).map!(b => b > 0x20 && b < 0x7f ? cast(char) b : '?').to!string;
      enforce(labels.length <= 128, "bad DNS name");
    }
    if (jumps)
      at = back;
    return labels.join(".");
  }
}

/// The header says that the answer did not fit.
private bool isCut(const ubyte[] message) {
  return message.length > 2 && (message[2] & 2) != 0;
}

/// The values of the records of the type in the answer to a question. Throws if the message is no answer
/// to it, or the server failed. No such name: no values.
string[] dnsAnswers(const ubyte[] question, const ubyte[] answer, DnsRecordType type) @trusted {
  auto r = MessageReader(answer);
  enforce(r.take(2) == question[0 .. 2], "the answer to another question");
  auto flags = r.number;
  auto code = flags & 15;
  enforce((flags & 0x8000) != 0 && (code == 0 || code == 3), "the DNS server answers with error " ~ code.to!string);
  enforce(r.number == 1, "the answer to another question");
  auto count = r.number;
  r.take(4);
  auto sent = MessageReader(question, 12);
  enforce(sent.name.toLower == r.name.toLower && sent.take(4) == r.take(4), "the answer to another question");
  string[] values;
  foreach (_; 0 .. count) {
    r.name; // the owner: another one after a CNAME
    auto kind = r.number, class_ = r.number;
    r.take(4);
    auto length = r.number;
    auto end = r.at + length;
    enforce(end <= answer.length, "cut DNS message");
    if (kind == typeNumber(type) && class_ == 1)
      final switch (type) {
      case DnsRecordType.aRecord:
        enforce(length == 4, "bad address record");
        values ~= r.take(4).map!(b => b.to!string).join(".");
        break;
      case DnsRecordType.aaaaRecord:
        ubyte[16] ip = r.take(length);
        values ~= new Internet6Address(ip, 0).toAddrString;
        break;
      case DnsRecordType.cnameRecord:
        values ~= r.name;
        break;
      case DnsRecordType.mxRecord:
        auto preference = r.number;
        values ~= preference.to!string ~ " " ~ r.name;
        break;
      case DnsRecordType.txtRecord:
        string text;
        while (r.at < end)
          text ~= r.take(r.take(1)[0]).map!(b => b >= 0x20 && b < 0x7f ? cast(char) b : '?').to!string;
        values ~= text;
        break;
      }
    r.at = end;
  }
  return values;
}

class DnsClient : IDnsResolver {
  protected string server;

  /// server: see serverAddressOf; "" = those of the system.
  this(string server = "") {
    this.server = server;
  }

  string[] lookup(string hostname, DnsRecordType type) {
    auto id = secureRandomBytes(2);
    ubyte[2] idBytes = id[0 .. 2];
    auto question = dnsQuestion(bigEndianToNative!ushort(idBytes), hostname, type);
    Exception failure;
    foreach (s; server.length ? [serverAddressOf(server)] : systemServers) {
      try {
        auto answer = askUdp(s, question);
        if (answer.isCut)
          answer = askTcp(s, question);
        return dnsAnswers(question, answer, type);
      } catch (Exception e)
        failure = e; // the next server
    }
    throw failure;
  }

  private static ubyte[] askUdp(ServerAddress s, const ubyte[] question) @trusted { // addresses of local variables are only lent
    auto connection = listenUDP(0, s.ip.canFind(':') ? "::" : "0.0.0.0"); // the system chooses a random port
    scope (exit)
      connection.close();
    auto address = resolveHost(s.ip, 0, false);
    address.port = s.port;
    auto end = MonoTime.currTime + answerTime;
    connection.send(question, &address);
    while (true) {
      auto left = end - MonoTime.currTime;
      enforce(left > Duration.zero, "the DNS server does not answer");
      NetworkAddress from;
      auto answer = connection.recv(left, new ubyte[4096], &from);
      // others could send packets to this port too
      if (from.toAddressString == address.toAddressString && from.port == address.port && answer.length >= 12 && answer[0 .. 2] == question[0 .. 2])
        return answer;
    }
  }

  private static ubyte[] askTcp(ServerAddress s, const ubyte[] question) {
    auto address = resolveHost(s.ip, 0, false);
    address.port = s.port;
    auto connection = connectTCP(address, anyAddress, answerTime);
    scope (exit)
      connection.close();
    connection.readTimeout = answerTime;
    connection.write(nativeToBigEndian(cast(ushort) question.length)[] ~ question);
    ubyte[2] length;
    connection.read(length[], IOMode.all);
    auto answer = new ubyte[bigEndianToNative!ushort(length)];
    connection.read(answer, IOMode.all);
    return answer;
  }
}

/// Addresses.
unittest {
  assert(serverAddressOf("192.0.2.53") == ServerAddress("192.0.2.53", 53));
  assert(serverAddressOf("192.0.2.53:5353") == ServerAddress("192.0.2.53", 5353));
  assert(serverAddressOf("2001:db8::53") == ServerAddress("2001:db8::53", 53));
  assert(serverAddressOf("[2001:db8::53]:54") == ServerAddress("2001:db8::53", 54));
  foreach (bad; ["", "dns.example.com", "192.0.2.53:0", "192.0.2.53:x", "[::1", "1:2:3"])
    assert(!isServerAddress(bad), bad);
}

/// Messages.
unittest {
  import std.exception : assertThrown;

  auto q = dnsQuestion(0x1234, "www.example.com", DnsRecordType.cnameRecord);
  assert(q.length == 12 + 17 + 4 && q[12] == 3);
  ubyte[] answer(ubyte code, ubyte count, const ubyte[] records) {
    auto m = q.dup;
    m[2] = 0x81;
    m[3] = cast(ubyte)(0x80 | code);
    m[7] = count;
    return m ~ records;
  }

  // www.example.com (pointer) CNAME app. + pointer to example.com
  const ubyte[] record = [0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, 6, 3, 'a', 'p', 'p', 0xc0, 16];
  assert(dnsAnswers(q, answer(0, 1, record), DnsRecordType.cnameRecord) == ["app.example.com"]);
  assert(dnsAnswers(q, answer(3, 0, null), DnsRecordType.cnameRecord) == [], "no such name");
  assertThrown(dnsAnswers(q, answer(2, 0, null), DnsRecordType.cnameRecord));
  assertThrown(dnsAnswers(q, answer(0, 1, record[0 .. $ - 3]), DnsRecordType.cnameRecord));
  auto loop = record.dup;
  loop[0 .. 2] = [0xc0, cast(ubyte) q.length];
  assertThrown(dnsAnswers(q, answer(0, 1, loop), DnsRecordType.cnameRecord));
  assertThrown(dnsAnswers(dnsQuestion(0x1234, "other.example.com", DnsRecordType.cnameRecord), answer(0, 1, record),
      DnsRecordType.cnameRecord));
  assertThrown(dnsQuestion(1, "a..b", DnsRecordType.aRecord));
}
