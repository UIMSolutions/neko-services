# One database, five programs: a hexagonal architecture in D

*How NEKO Database turns one source tree into a cloud server, a headless service, a desktop program, a command line and a
library, and what it took to replace the storage without touching the SQL engine.*

Most database front ends start as a server with a web page. Then somebody wants it without the page, for automation.
Somebody else wants it on a laptop, without a login. The operations team wants PostgreSQL underneath instead of files. If
business rules, HTTP handlers and file access are mixed, each of these wishes is a rewrite.

NEKO Database is an in-memory column database in the style of SAP HANA Cloud, written in D with vibe.d. It is not SAP HANA
and contains no SAP software. It stores tables in columns with dictionary encoding, answers SQL, REST and OData, keeps
tenants apart, and adds what a managed database service offers around the engine: instances, workload classes, monitoring,
advisors, calculation views and data products. This article describes the structure that lets all of this run in very
different places.

## The rule: dependencies point inwards

The code has six layers, and one rule for their imports:

| Layer | Knows | Does not know |
|---|---|---|
| `domain` | Tables, values, tenants, roles | Everything else |
| `ports` | Interfaces in words of the domain | Who implements them |
| `application` | Use cases, built on ports | HTTP, SQL databases, files, templates |
| `persistence`, `infrastructure` | One technology each | Use cases |
| `presentation` | HTTP, HTML, the command line | How data is stored |
| `composition` | Everything, but only to connect it | |

A rule that nobody checks lasts until the first deadline. So a test reads the imports of every module and fails on a wrong
one. While this version was being built, that test found a module of the domain that imported the whole web framework for a
single type.

## Five programs, one host

In D, the build tool `dub` describes variants of a program as *configurations*. Each of ours picks an entry point of a few
lines and leaves out what it does not need:

- **server**: web console, REST, OData and health checks, with login, tenants and roles
- **service**: the same without a single line of the web console
- **desktop**: the console in a native window, for the person at the computer
- **cli**: a client of a running server
- **library**: no entry point; an embedded database, a typed client, or the whole service inside another D program

The first three start the same object, `DatabaseHost`. The desktop program is the interesting case. It has no user interface
of its own: it starts the host on a free port of the local machine, opens a window and shows the web console there. It has no
login either, which raises the question of who else on the computer could open that port. The answer is a random key that
only the window receives. Without it, the console refuses every request.

## Replacing the storage: find the smallest port

The first idea for five storages (memory, files, SQLite, PostgreSQL, MongoDB) is one set of repositories per technology:
users, roles, tenants, logs, backups, tables. That is about thirty classes, each with its own bugs.

The data gave a better answer. Queries run in memory; the storage only has to make the result durable. What all
repositories need is therefore very little: read, write, append, list and remove named sequences of bytes. That is the
whole port, `IBlobStore`. The repositories are written once, on top of it, and each technology is a single class.

Tenants profit from the same idea. A `ScopedBlobStore` puts a prefix in front of every key and refuses to leave it. Code that
works for one tenant gets a storage in which the other tenants do not exist.

The price should be named as well: **there is exactly one server per storage.** Tables live in the memory of that server, and
a second one would overwrite its changes. The port has a method for this, `claim`, and every technology fulfils it in its own
way: a file lock for files and SQLite, a session lock in PostgreSQL. MongoDB offers nothing comparable, so there the server holds a
lease of twenty seconds and renews it every five. If it crashes, its successor waits until the lease has expired. More
read capacity comes from replication, not from a second instance.

## One set of interfaces for both ends of the wire

With `vibe.web.rest`, a REST interface is a D interface with annotations. The server implements it; on the other side, the same
interface generates the client. The command line uses this client, and through the library any other program can, too:

```d
auto db = new HdbClient("https://db.example.com");
db.login("acme", "ada", password);
auto result = db.sql.execute("SELECT SUM(amount) FROM orders");
```

If somebody renames a parameter, the client does not fail at a customer. It fails to compile, or follows along.

Import and export take the same route as everybody else. They do not reach into the tables; they issue SQL as the user who
asked. Rights, tenant, audit and workload limits apply without a second implementation, and an import is one transaction:
if row 9,000 is wrong, rows 1 to 8,999 are not there either.

## A console without a build step

The console is rendered on the server with Diet templates and Tabler; htmx replaces parts of the page. The JavaScript we
wrote fits into one small file, for sidebars, dialogs and confirmations. Templates, styles, icons and scripts are compiled into
the program. So deployment is a single file, and the console works in a network without internet access.

The texts are available in English, German, French and Japanese. The English text itself is the key. A missing translation
therefore shows English, never `error.import.17`, and a script in the test run lists everything that lacks a translation.

## Leaving in good order

Platforms stop programs all the time: for a new version, for maintenance, to move them. What happens then decides whether
users notice. On SIGTERM, NEKO Database first reports "not ready" under `/health/ready`, so that the load balancer stops
sending requests. After a configurable delay the port closes, the running requests get time to finish, and the storage is
closed. `/health/live` keeps saying yes the whole time, because a program that is saying goodbye does not need to be
restarted.

The same program runs under Podman, Docker and Kubernetes, on SAP BTP with Cloud Foundry, and as a Flatpak. Only
environment variables differ.

## What the tests taught us

Four findings that reading the code had not shown:

1. **A log can feed itself.** When MongoDB stopped, its driver logged two lines for each failed attempt. Our application log
   stored every line, in MongoDB. Each of these writes failed and logged two more lines. A forgotten test server wrote more
   than a gigabyte of log in under an hour and kept growing in memory. Now entries wait in memory while the storage is down,
   with a pause between attempts, and are written afterwards.
2. **A lock has to hold against yourself.** The first file lock worked between processes, but not between two databases in the
   same process, which is exactly what a library user can create.
3. **An error message is a promise.** While the storage was down, an INSERT failed with a clear message, but the row stayed
   visible until the next restart. Now a statement that the storage does not take is taken back in memory as well.
4. **A test that cannot fail is not a test.** One comparison in our own script was written so that it always succeeded. It
   looked as good as the others.

## What we would do the same way again

- **Look for the smallest port.** A handful of methods for bytes did more than thirty specialised repositories would have.
- **Let a test guard the architecture.** It costs seconds and never gets tired.
- **Build variants, not forks.** A program for the desktop and one for the cloud can share everything except the first
  ten lines.
- **Say what the system does not do.** One server per storage, no unique keys, no distributed transactions: those who know
  this beforehand can plan for it.

The structure is not free. There are more files than in a program that does everything in its handlers, and the path of a
request passes more stations. In return, the wishes from the beginning, without the page, without the login, with a
different database, became an entry point, a key and a class.

---

*Technical details: [README](../README.md), [UML diagrams](../uml.md), [NAF 4.1 views](../nafv41.md).*
