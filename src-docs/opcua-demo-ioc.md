# OPC UA Demo IOC

Dec 11, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 11 December 2026 | Initial tutorial for discussion |
| 0.2 | 14 December 2026 | Review changes: Relevant tools section in Appendix B, TSE values listed, wording fixes |

## Introduction

This report shows how to build a small IOC that serves five PVs connected to variables (nodes) on an OPC UA server, using the opcua support module. The same IOC talks to a PLC or to the OPC UA server simulation that will be provided separately; only the server address and node names change.

- Purpose: a worked example of an OPC UA IOC that engineers can build, run, check and use as the pattern for real PLC IOCs.
- Scope: how the opcua module connects records to OPC UA nodes, the demo process and its node list, the record links, the startup script, server information PVs, diagnostics in the IOC shell, pointing the IOC at a PLC, and a short note on OPC UA security.
- Prerequisite: a host prepared with the EPICS Host Configuration Design, Appendix A, with EPICS base, open62541 and the opcua module built as in EPICS Base, Modules & IOCs Build, Appendix A.
- Out of scope: the OPC UA server simulation itself, OPC UA security setup (certificates and user login), structured data (the `opcuaItem` record), operator screens, and running the IOC as a service.

The IOC is built and run by hand in the engineer's home directory, in `~/opcua-demo-ioc`, as described for development IOCs in the host configuration design.

Each section ends with links to the matching part of the [EPICS OPC UA Device Support documentation](https://epics-modules.github.io/opcua/index.html). That site describes the next release (0.12); the [Cheat Sheet](https://epics-modules.github.io/opcua/reference/cheat_sheet.html#cheat-sheet) (PDF) applies to release 0.11, the series this demo uses.

## How an IOC talks to OPC UA

The IOC is an OPC UA client: it opens a connection to the server and maps each OPC UA variable to one EPICS record. The opcua module provides the device support (`DTYP "OPCUA"`) and the IOC shell commands; open62541 provides the OPC UA protocol underneath.

| Term | Meaning |
| --- | --- |
| Server | The OPC UA server, in a PLC or the simulation. It listens on TCP port 4840 by default, at a URL such as `opc.tcp://localhost:4840` |
| Node | A variable on the server, such as a temperature. The opcua documentation also calls it an item |
| NodeId | The node's address: a namespace index and an identifier, for example `ns=2;s=Demo.Temperature` (string) or `ns=2;i=1001` (number) |
| Namespace | A numbered group of nodes. Namespace Index 0 holds the standard nodes every server has; a server's own variables are in 1 or higher |
| Session | A named connection from the IOC to one server, created in the startup script with `opcuaSession`. One IOC can have several |
| Subscription | A named request, within a session, for the server to send value changes at a set publishing interval. Created with `opcuaSubscription` |

How records use them:

- Each OPC UA record has `DTYP` set to `OPCUA` and an `INP` or `OUT` link naming a session or subscription and a NodeId.
- Input records linked to a subscription use `SCAN "I/O Intr"`: they process whenever the server sends a new value, with no polling.
- Output records write to the server when they process. Linked to a subscription, they are also updated when the value changes on the server, so the PV always shows the server's value.
- The session reconnects by itself. While it is down, every OPC UA record has severity `INVALID` and status `COMM`.

Module documentation: [OPC UA Terms and Concepts](https://epics-modules.github.io/opcua/explanation/opcua_concepts.html#opc-ua-terms-and-concepts) · [The OPC UA Device Support](https://epics-modules.github.io/opcua/explanation/opcua_concepts.html#the-opc-ua-device-support)

## The Example Demo process and its OPC UA nodes

The demo example (which we can run up step-by-step in Appendix B) is a heater with a temperature, a setpoint, an on/off command, a state and a heartbeat counter: five OPC UA nodes in namespace 2, each served by one PV. The OPC UA server, whether the simulation or a PLC programmed for the demo, must provide these nodes with these names and data types.

| PV | Record type | NodeId | OPC UA data type | Access | Meaning |
| --- | --- | --- | --- | --- | --- |
| `DEMO:Temperature` | `ai` | `ns=2;s=Demo.Temperature` | `Double` | Read | Measured temperature, degC |
| `DEMO:Setpoint` | `ao` | `ns=2;s=Demo.Setpoint` | `Double` | Read, write | Temperature setpoint, 0 to 80 degC |
| `DEMO:HeaterOn` | `bo` | `ns=2;s=Demo.HeaterOn` | `Boolean` | Read, write | Heater on (`true`) or off (`false`) |
| `DEMO:Status` | `mbbi` | `ns=2;s=Demo.Status` | `Int32` | Read | 0 Off, 1 Heating, 2 At setpoint, 3 Fault |
| `DEMO:Heartbeat` | `longin` | `ns=2;s=Demo.Heartbeat` | `UInt32` | Read | Counter the server increments once a second |

The record type follows the data type and the direction:

- Numbers with units and decimals (`Double`) use `ai` for reading and `ao` for writing.
- On/off values (`Boolean`) use `bi` and `bo`; `ZNAM` and `ONAM` give the states names.
- A small set of numbered states (`Int32`) uses `mbbi` or `mbbo`, with a name for each value; a state can also raise an alarm, as Fault does here.
- Whole numbers (`Int32`, `UInt32`) use `longin` and `longout`. These hold values up to 2147483647; a `UInt32` that can go higher needs `int64in` or `int64out`.

The IOC also serves 10 standard server information PVs, `DEMO:Server:*`, read from namespace 0 (see The startup script).

Module documentation: [Standard Record Types](https://epics-modules.github.io/opcua/reference/record_types.html#standard-record-types) · [PLC data types and EPICS record types](https://epics-modules.github.io/opcua/how-to/plc_configuration.html#example-plc-data-types-and-epics-record-type-compatibility)

## Record links

An OPC UA record's `INP` or `OUT` field names a subscription or session, then a NodeId, then any options:

```text
@<subscription or session> ns=<namespace>;s=<string id> [<option>=<value> ...]
@<subscription or session> ns=<namespace>;i=<number id> [<option>=<value> ...]
```

The demo's temperature and setpoint records:

```text
record(ai, "$(P)Temperature") {
    field(DESC, "Heater temperature")
    field(DTYP, "OPCUA")
    field(INP,  "@$(SUBS) ns=2;s=Demo.Temperature")
    field(SCAN, "I/O Intr")
    field(TSE,  "-2")
    field(EGU,  "degC")
    field(PREC, "1")
}

record(ao, "$(P)Setpoint") {
    field(DESC, "Heater setpoint")
    field(DTYP, "OPCUA")
    field(OUT,  "@$(SUBS) ns=2;s=Demo.Setpoint")
    field(EGU,  "degC")
    field(PREC, "1")
    field(DRVL, "0")
    field(DRVH, "80")
}
```

| Field | What it does |
| --- | --- |
| `DTYP "OPCUA"` | Uses the opcua device support |
| `INP` / `OUT` | The link: `@$(SUBS)` is the subscription, filled in by a macro when the database is loaded, followed by the NodeId |
| `SCAN "I/O Intr"` | Processes the input record each time the subscription delivers a new value |
| `TSE "-2"` | Takes the record's timestamp from the OPC UA value (the server's time) rather than from the IOC. Other values:<br>• 0 (the default): the IOC's current time<br>• -1: the best time source of the IOC's time stamp driver<br>• 1 to 255: the time of that numbered generalTime event |
| `DRVL`, `DRVH` | Limits what can be written: a `caput` outside 0 to 80 is clipped before it reaches the server |

Link options used most often (all from the module's cheat sheet):

| Option | Default | Use |
| --- | --- | --- |
| `monitor` | `y` | On an output linked to a subscription: `y` also updates the record when the server's value changes; `n` writes only |
| `sampling` | publishing interval | How often the server samples the node, in ms |
| `deadband` | `0` | Only send changes larger than this |
| `qsize` | `1` | Server-side queue size; the default 1 means no queueing. Raise it so fast changes are not lost between publishing intervals |
| `timestamp` | `server` | Use the server timestamp or the source (device) timestamp |
| `bini` | `read` | What an output does at IOC start: read the server's value, ignore it, or write its own value |

With `bini=read` (the default), `DEMO:Setpoint` and `DEMO:HeaterOn` start with the server's current values, so restarting the IOC never changes the process.

Module documentation: [General INP/OUT Link Field Format](https://epics-modules.github.io/opcua/how-to/record_configuration_scalar.html#general-inp-out-link-field-format) · [Available Options](https://epics-modules.github.io/opcua/how-to/record_configuration_scalar.html#available-options) · [Input Records with Monitor](https://epics-modules.github.io/opcua/how-to/record_configuration_scalar.html#example-input-records-with-monitor) · [Output Records with Monitor](https://epics-modules.github.io/opcua/how-to/record_configuration_scalar.html#example-output-records-with-monitor-bidirectional-mode) · EPICS base: [TSE field](https://docs.epics-controls.org/projects/base/en/latest/dbCommonRecord.html#miscellaneous-fields)

## The startup script

The startup script creates one session and one subscription before loading the records that use them, then starts the IOC:

```text
#!../../bin/linux-x86_64/opcuaDemo

< envPaths

cd "${TOP}"

## Register all support components
dbLoadDatabase "dbd/opcuaDemo.dbd"
opcuaDemo_registerRecordDeviceDriver pdbbase

## OPC UA server to connect to: the simulation, or a PLC
epicsEnvSet("OPCUA_URL", "opc.tcp://localhost:4840")

## One session (connection) to the server, without OPC UA security,
## and one subscription that sends value changes every 500 ms
opcuaSession OPC1 $(OPCUA_URL) sec-mode=None
opcuaSubscription SUB1 OPC1 500

## Load record instances
dbLoadRecords("db/opcuaDemo.db", "P=DEMO:,SUBS=SUB1")

## Server information records, loaded straight from the opcua module
dbLoadRecords("$(OPCUA)/exampleTop/TemplateDbSup/AnyServerDb/opcuaServerInfo.template", "P=DEMO:,R=Server:,SESS=OPC1")
dbLoadRecords("$(OPCUA)/exampleTop/TemplateDbSup/AnyServerDb/opcuaServerStats.template", "P=DEMO:,R=Server:,SESS=OPC1,SUBS=SUB1")

cd "${TOP}/iocBoot/${IOC}"
iocInit
```

| Line | What it does |
| --- | --- |
| `epicsEnvSet("OPCUA_URL", ...)` | The server address, in one place. Change it to point the IOC at another server |
| `opcuaSession OPC1 $(OPCUA_URL) sec-mode=None` | Creates the session `OPC1`. `sec-mode=None` connects without OPC UA security; without it the module asks for the best security the server offers |
| `opcuaSubscription SUB1 OPC1 500` | Creates the subscription `SUB1` on `OPC1`, with a publishing interval of 500 ms. Each PV then updates at most twice a second: see How server changes reach a PV |
| `dbLoadRecords("db/opcuaDemo.db", ...)` | Loads the five demo records, with `P` as the PV prefix and `SUBS` as the subscription they use |
| `dbLoadRecords("$(OPCUA)/.../opcuaServerInfo.template", ...)` and the same for `opcuaServerStats.template` | Loads the standard server information records straight from the opcua module. `$(OPCUA)` is the module's top directory: `make` copies it from `configure/RELEASE` into `envPaths`, which the script reads first |
| `iocInit` | Starts the IOC. The session then connects, and keeps retrying every few seconds while the server is unreachable |

Sessions and subscriptions must be created before `iocInit`. The IOC starts and serves its PVs whether or not the server is reachable.

Server information PVs: the opcua module ships two templates that read standard nodes in namespace 0, which every OPC UA server provides. The startup script loads them where they are, in the module's `exampleTop/TemplateDbSup/AnyServerDb` directory, so the IOC keeps no copy of them.

| Template | PVs (prefix `DEMO:Server:`) | Read |
| --- | --- | --- |
| `opcuaServerInfo.template` | `ManufacturerName`, `ProductName`, `SoftwareVersion` | Once, when the session connects |
| `opcuaServerStats.template` | `ServerState`, `CurrentTime`, `CurrentSessionCount`, `CurrentSubscriptionCount`, `CumulatedSessionCount`, `CumulatedSubscriptionCount` | Through the subscription |
| `opcuaServerStats.template` | `StartTime` | Once, when the session connects |

`DEMO:Server:ServerState` is the quickest check that the IOC is talking to the server: it reads Running with no alarm when connected. Check its severity too, because a record that has never connected also shows Running, its first state, but with `INVALID` severity.

Module documentation: [opcuaSession](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#command-opcuasession) · [opcuaSubscription](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#command-opcuasubscription) · [Session options](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#table-of-session-options) · [Start Up Command File st.cmd](https://epics-modules.github.io/opcua/tutorials/build_application.html#start-up-command-file-st-cmd)

## How server changes reach a PV

A PV does not update on every change at the server. With the demo's settings, each PV updates at most once per publishing interval (500 ms) and shows the latest value; changes in between are lost. To see more of them, shorten the publishing interval or queue values on the server.

A value travels from the OPC UA node to the PV in five steps:

1. **Sampling.** The server checks the node every sampling interval: the `sampling` link option, which defaults to the subscription's publishing interval. A change that comes and goes between two samples is never seen.
2. **Server queue.** Each record's node has a queue on the server of `qsize` values, default 1. With 1, a new sample replaces the one waiting, so only the latest value is kept. This is generally a sensible default setting for EPICS to reflect the current "live" values.
3. **Publishing.** Once per publishing interval the server sends everything waiting in the subscription's queues, in one message. Nodes that have not changed send nothing.
4. **Client queue.** The IOC adds each value it receives to the record's own queue (`cqsize`, by default 1.5 × `qsize` and at least 3).
5. **Record processing.** The record processes once for each queued value, in order. Each value keeps the server's timestamp. Several values sent together therefore process the record several times within a millisecond.

The table shows what `DEMO:Temperature` did with the simulation changing the temperature 10 times a second, measured with `camonitor` over 5 s:

| Subscription and link settings | PV updates per second | What the PV shows |
| --- | --- | --- |
| `opcuaSubscription SUB1 OPC1 500`, default link (the demo) | 2 | The latest value every 500 ms; 4 of every 5 changes are lost |
| `opcuaSubscription SUB1 OPC1 100`, default link | 10 | Every change, about 100 ms after the last |
| `opcuaSubscription SUB1 OPC1 500`, link option `qsize=10` | 10 | Every change, but in bursts of 5 updates every 500 ms; the timestamps are still 100 ms apart |

Choosing the settings:

- **To follow a value live** (displays, alarms, control), set the publishing interval to the update rate you need, for example `opcuaSubscription SUB1 OPC1 100`. A shorter interval means more network traffic and more work for the server.
- **To keep every change** (archiving, fast transients) without publishing faster, add `sampling` and `qsize` to the record's link: `sampling` at the rate the value changes, and `qsize` at least the number of samples in one publishing interval. For example, `field(INP, "@$(SUBS) ns=2;s=Demo.Temperature sampling=100 qsize=10")`. Expect bursts: forward links and CA monitors on the record also see the values in bursts.
- **For PVs with different needs**, create one subscription per update rate (for example `SUB1` at 100 ms and `SUB2` at 1000 ms) and point each record at the right one with the `SUBS` macro or the link.

The server can grant different values from those requested. `opcuaShow DEMO:Temperature 1` shows them as granted(requested), for example `sampling=500(-1) qsize=1(1) cqsize=3`, where -1 means "use the publishing interval".

The simulation reports every change it makes, whatever the sampling interval, so for it `qsize` alone is enough. A PLC normally samples only at the interval requested, so set `sampling` as well when moving to a PLC.

## Diagnostics in the IOC shell

`opcuaShow` is the main troubleshooting command: it reports the state of a session, a subscription or a single record's node. `help opcua*` at the `epics>` prompt lists every opcua command with its arguments.

| Command | Shows or does |
| --- | --- |
| `opcuaShow OPC1` | The session: URL, connect status, session and channel state, security mode, number of items and subscriptions |
| `opcuaShow OPC1 1` | The same, plus one line per subscription |
| `opcuaShow SUB1 1` | The subscription and every item in it: NodeId, record, state (up or down) and last OPC UA status |
| `opcuaShow DEMO:Temperature 1` | One record's node: its state, status and the OPC UA data type the server reported |
| `opcuaOptions OPC1 debug=1` | Prints each connection attempt and its result; `debug=0` turns it off again |
| `opcuaDisconnect OPC1` | Disconnects the session and stops it reconnecting |
| `opcuaConnect OPC1` | Connects again and restarts automatic reconnection |
| `dbpr DEMO:Temperature 1` | The record's fields, including `INP`, `STAT` and `SEVR` |

What the output means:

- `connect status=Good` and `sessionState=Activated`: the session is connected.
- `connect status=BadDisconnect` and `sessionState=Closed`: the server could not be reached. Check the URL, that the server is running, and that port 4840 is open between the hosts.
- An item with `state=down` and `status=BadServerNotConnected`: its session is not connected.
- An item with `status=BadNodeIdUnknown`: the session is connected, but the server has no node with that NodeId. Check the namespace index and the spelling, which is case sensitive.
- With `debug=1`, a failed attempt prints `Session OPC1 irrecoverably failed: BadDisconnect`. Despite the wording, the session keeps retrying every few seconds.

From another terminal, `caget -a` shows each PV's status and severity: `COMM INVALID` means the IOC has no current value from the server.

Module documentation: [opcuaShow](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#command-opcuashow) · [Reading the output](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#reading-the-output) (written for 0.12, whose verbosity levels differ slightly from 0.11.2) · [opcuaConnect / opcuaDisconnect](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#commands-opcuaconnect-opcuadisconnect) · [opcuaOptions](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#command-opcuaoptions) · [Debugging and Tracing](https://epics-modules.github.io/opcua/how-to/debugging.html#debugging-and-tracing)

## Pointing the IOC at a PLC

Moving from the simulation to a PLC changes two things: the server URL in the startup script, and the NodeIds in the database. The records, the build and the rest of the startup script stay the same.

- URL: set `OPCUA_URL` to the PLC's OPC UA endpoint, for example `opc.tcp://<PLC address>:4840`. The PLC's OPC UA server must be enabled, and must accept connections without security if `sec-mode=None` stays in the script.
- NodeIds: each PLC vendor names its variables differently, so take the namespace index and identifiers from the PLC project, or browse the server with a generic OPC UA client such as UaExpert.
- Namespace index: a server can number its namespaces differently after a change to its configuration. `opcuaMapNamespace OPC1 <index> <namespace URI>` makes the IOC look up the index by the namespace's URI, which stays fixed.
- Limits: some PLCs limit how many nodes one request may carry. The cheat sheet's Siemens S7-1500 example sets `opcuaOptions PLC nodes-max=1000`.

As an illustration, the opcua module's example for a Siemens S7-1500 (in `exampleTop/DeviceDbApp/S7-1500Db` of the module) uses namespace 3 and string identifiers naming the data block and variable in quotes, which must be escaped inside the record link:

```text
field(INP, "@$(SUBS) ns=3;s=\"Data_block_1\".\"myInt\"")
```

Module documentation: [Configuring the OPC UA Server on a Siemens S7-1500](https://epics-modules.github.io/opcua/how-to/plc_configuration.html#configuring-the-opc-ua-server-on-a-siemens-s7-1500-series-plc) · [opcuaMapNamespace](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#command-opcuamapnamespace) · [Session options, including nodes-max](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#table-of-session-options) · [Using UaExpert](https://epics-modules.github.io/opcua/how-to/debugging.html#using-uaexpert-external-tool)

## OPC UA security

RECOMMENDATION: to begin with, disable encryption and security features while building up the baseline installation and learning EPICS. When the basic system is operational, THEN consider adding encryption to the OPC-UA server (PLC) if this is a priority. Until then, simply skip this section.

\
The demo connects with no OPC UA security (`sec-mode=None`): messages are neither signed nor encrypted, and the IOC logs in anonymously. That is acceptable on the isolated LAN of the host configuration design, but the module treats an IOC as a production system, and a PLC may refuse unsecured connections. The full procedure is in the module's `Using-Security.md`, at the top of the opcua directory.

OPC UA security has two parts:

- Communication security: the IOC and the server each hold an X.509 certificate and private key, and each must trust the other's certificate. The message security mode is None, Sign, or SignAndEncrypt, and a security policy (such as Basic256Sha256) sets the algorithms.
- Identity: the IOC logs in anonymously (the default), with a user name and password, or with a user certificate. Logging in with a user certificate needs open62541 1.4 or newer; with open62541 1.3, as built for this demo, only anonymous and user name logins work.

The IOC shell commands, all run before iocInit:

| Command or option | Purpose |
| --- | --- |
| `opcuaSetupPKI <directory>` | The IOC's certificate store: trusted server and CA certificates in `trusted/certs`, CA revocation lists in `trusted/crl`, intermediate issuer certificates in `issuers/certs` and their revocation lists in `issuers/crl` |
| `opcuaClientCertificate <cert> <key>` | The IOC's own certificate (PEM or DER) and private key (PEM) |
| `opcuaSaveRejected <directory>` | Saves certificates of servers the IOC does not trust, so an engineer can check them and copy them into `trusted/certs` |
| `sec-mode`, `sec-policy` (session options) | The security mode and policy to ask for; without `sec-mode` the IOC picks the best the server offers |
| `sec-id` (session option) | A file, readable only by the IOC's account, holding `user=` and `pass=` lines, or `cert=` and `key=` lines, for logging in |
| `opcuaShowSecurity OPC1` | Asks the server which endpoints and security settings it offers |

Points to settle before using security in production:

- Certificates name the IOC's host (its URI is `urn:<ioc>@<host>:EPICS:IOC`) and so depend on correct host names and DNS on both sides.
- Trusting a certificate is the weak point: only trust a server certificate after checking that it really came from that server, for example by its thumbprint.
- For more than a few IOCs, a small certificate authority (for example with the Xca tool) is easier to manage than trusting each self-signed certificate one by one.

Use `sec-id` for the identity file. The IOC shell help in opcua v0.11.2 lists this option as `ident-file`, but the module does not accept that name: it prints `unknown option 'ident-file' - ignored` and the IOC logs in anonymously.

Module documentation: [Configuring OPC UA Security](https://epics-modules.github.io/opcua/how-to/security_configuration.html#configuring-opc-ua-security) · [OPC UA Security Concepts](https://epics-modules.github.io/opcua/explanation/security_concepts.html#opc-ua-security-concepts) · [Security commands](https://epics-modules.github.io/opcua/reference/iocsh_commands.html#opc-ua-security-management) · [Identity](https://epics-modules.github.io/opcua/how-to/security_configuration.html#identity-server-side-user-authentication) · [Trusting a Server Certificate](https://epics-modules.github.io/opcua/how-to/security_configuration.html#trusting-a-server-certificate) · [Creating Application Instance Certificates](https://epics-modules.github.io/opcua/how-to/security_configuration.html#creating-application-instance-certificates)

## Appendix A: Demo IOC tutorial

Create the demo IOC in `~/opcua-demo-ioc`, build it, run it and check it. Run every step as yourself, in a login shell, with no `sudo`. Steps 1 to 9 work without an OPC UA server: the IOC starts, serves its PVs and keeps trying to connect.

The IOC directory, as `tree ~/opcua-demo-ioc` shows it once Step 4 is done. Step 1 creates everything except `opcuaDemoApp/Db/opcuaDemo.db`. The ◀ markers are added here, not printed by `tree`: they mark the files you create or edit. Every path in the steps is relative to `~/opcua-demo-ioc`.

`tree` is not installed by default; an administrator can add it with `sudo apt install tree`.&#32;

```text
/home/<user>/opcua-demo-ioc
├── Makefile
├── configure
│   ├── CONFIG
│   ├── CONFIG_SITE
│   ├── Makefile
│   ├── RELEASE              ◀ Step 2: edit
│   ├── RULES
│   ├── RULES.ioc
│   ├── RULES_DIRS
│   └── RULES_TOP
├── iocBoot
│   ├── Makefile
│   └── iocopcuaDemo
│       ├── Makefile
│       └── st.cmd           ◀ Step 6: replace
└── opcuaDemoApp
    ├── Db
    │   ├── Makefile         ◀ Step 4: edit
    │   └── opcuaDemo.db     ◀ Step 4: create
    ├── Makefile
    └── src
        ├── Makefile         ◀ Step 3: edit
        └── opcuaDemoMain.cpp

7 directories, 17 files
```

The build in Step 5 adds the following. `make` writes them again on every build, so never edit them:

- `bin/linux-x86_64`: the IOC program, `opcuaDemo`
- `db`: the installed database file, `opcuaDemo.db`
- `dbd`: the IOC's database definitions, `opcuaDemo.dbd`
- `lib`: libraries built by the IOC's own code (none for this IOC)
- `O.Common` and `O.linux-x86_64` in `configure`, `opcuaDemoApp/Db` and `opcuaDemoApp/src`: intermediate build files
- `iocBoot/iocopcuaDemo/envPaths`: the module paths from `configure/RELEASE`, which `st.cmd` reads

Two `make` commands look after these. Run both from `~/opcua-demo-ioc`:

- `make` builds whatever has changed since the last build and installs it into the directories above. Run it after you edit a database file or the IOC's source code.
- `make clean uninstall` deletes everything in the list above. Only the files that `makeBaseApp.pl` created and the ones you wrote are left. After you change any part of the build system (a `Makefile`, or a file in `configure/` such as `configure/RELEASE`), run `make clean uninstall` and then `make`. A plain `make` does not always notice those changes and can keep results built with the old settings.

### Step 1: Create the application

Creates: the IOC's top directory, `~/opcua-demo-ioc`, and its subdirectories.

```text
opcua-demo-ioc
├── configure
├── iocBoot
│   └── iocopcuaDemo
└── opcuaDemoApp
    ├── Db
    └── src
```

```text
mkdir ~/opcua-demo-ioc
cd ~/opcua-demo-ioc
makeBaseApp.pl -t ioc opcuaDemo
makeBaseApp.pl -i -t ioc -p opcuaDemo opcuaDemo
```

`-p opcuaDemo` names the application the IOC boots, so the second command does not stop to ask. Then check:

```text
find . -type d
```

The output should list `configure`, `opcuaDemoApp/Db`, `opcuaDemoApp/src` and `iocBoot/iocopcuaDemo`.

### Step 2: Name the opcua module

File: `configure/RELEASE`

```text
opcua-demo-ioc
└── configure
    └── RELEASE   ◀ edit
```

The IOC needs to know where the opcua module is. EPICS Base, Modules & IOCs Build installs it under `/opt/epics/support/opcua/`, in a directory named after its version. List it to find the exact path:

```text
ls -d /opt/epics/support/opcua/*
```

The output should be `/opt/epics/support/opcua/v0.11.2`. This is the opcua EPICS module. `/usr/local` holds the open62541 library that the module is built on; the IOC does not need that path.

Open `configure/RELEASE` (relative to `~/opcua-demo-ioc`) in an editor and add this line just above the `EPICS_BASE` line:

```text
OPCUA = /opt/epics/support/opcua/v0.11.2
```

`EPICS_BASE` must stay the last module in the file, so that the modules above it are found first. Save the file, then check both lines:

```text
grep -E '^(OPCUA|EPICS_BASE)' configure/RELEASE
```

The output should be the `OPCUA` line, followed by the `EPICS_BASE` line that `makeBaseApp.pl` wrote:

```text
OPCUA = /opt/epics/support/opcua/v0.11.2
EPICS_BASE = /opt/epics/base/7.0.10
```

### Step 3: Add opcua to the IOC program

File: `opcuaDemoApp/src/Makefile`

```text
opcua-demo-ioc
└── opcuaDemoApp
    └── src
        └── Makefile   ◀ edit
```

Open `opcuaDemoApp/src/Makefile` in an editor. Add the opcua database definitions under the comment `# Include dbd files from all support applications:`, and the opcua library under `# Add all the support libraries needed by this IOC`. Leave the lines starting with `#` as they are: they are comments. The edited part of the file should read:

```text
# opcuaDemo.dbd will be made up from these files:
opcuaDemo_DBD += base.dbd

# Include dbd files from all support applications:
#opcuaDemo_DBD += xxx.dbd
opcuaDemo_DBD += opcua.dbd

# Add all the support libraries needed by this IOC
#opcuaDemo_LIBS += xxx
opcuaDemo_LIBS += opcua
```

The library line must stay above the file's last `opcuaDemo_LIBS` line, `opcuaDemo_LIBS += $(EPICS_BASE_IOC_LIBS)`, because a library is linked before the libraries it uses. Save the file, then check:

```text
grep -E '^opcuaDemo_(DBD|LIBS)' opcuaDemoApp/src/Makefile
```

The output should be:

```text
opcuaDemo_DBD += base.dbd
opcuaDemo_DBD += opcua.dbd
opcuaDemo_LIBS += opcua
opcuaDemo_LIBS += $(EPICS_BASE_IOC_LIBS)
```

The opcua library already records where open62541 is installed, so nothing about open62541 is needed here.

Module documentation (Steps 1 to 3): [Create an IOC for OPC UA from Scratch](https://epics-modules.github.io/opcua/tutorials/build_application.html#create-an-ioc-for-opc-ua-from-scratch)

### Step 4: Add the databases

Files: `opcuaDemoApp/Db/opcuaDemo.db` and `opcuaDemoApp/Db/Makefile`

```text
opcua-demo-ioc
└── opcuaDemoApp
    └── Db
        ├── Makefile       ◀ edit
        └── opcuaDemo.db   ◀ create
```

Create the file `opcuaDemoApp/Db/opcuaDemo.db` in an editor, with the five demo records below as its content, and save it:

```text
# Demo heater process, connected to OPC UA nodes in namespace 2.
# Macros:
#   P     PV name prefix, for example DEMO:
#   SUBS  OPC UA subscription the records are monitored through

# Measured temperature (OPC UA Double, read only)
record(ai, "$(P)Temperature") {
    field(DESC, "Heater temperature")
    field(DTYP, "OPCUA")
    field(INP,  "@$(SUBS) ns=2;s=Demo.Temperature")
    field(SCAN, "I/O Intr")
    field(TSE,  "-2")
    field(EGU,  "degC")
    field(PREC, "1")
}

# Temperature setpoint (OPC UA Double, read and write)
record(ao, "$(P)Setpoint") {
    field(DESC, "Heater setpoint")
    field(DTYP, "OPCUA")
    field(OUT,  "@$(SUBS) ns=2;s=Demo.Setpoint")
    field(EGU,  "degC")
    field(PREC, "1")
    field(DRVL, "0")
    field(DRVH, "80")
}

# Heater on/off command (OPC UA Boolean, read and write)
record(bo, "$(P)HeaterOn") {
    field(DESC, "Heater on/off")
    field(DTYP, "OPCUA")
    field(OUT,  "@$(SUBS) ns=2;s=Demo.HeaterOn")
    field(ZNAM, "Off")
    field(ONAM, "On")
}

# Process state (OPC UA Int32, read only)
record(mbbi, "$(P)Status") {
    field(DESC, "Heater state")
    field(DTYP, "OPCUA")
    field(INP,  "@$(SUBS) ns=2;s=Demo.Status")
    field(SCAN, "I/O Intr")
    field(ZRVL, "0")
    field(ZRST, "Off")
    field(ONVL, "1")
    field(ONST, "Heating")
    field(TWVL, "2")
    field(TWST, "At setpoint")
    field(THVL, "3")
    field(THST, "Fault")
    field(THSV, "MAJOR")
}

# Counter the server increments every second (OPC UA UInt32, read only)
record(longin, "$(P)Heartbeat") {
    field(DESC, "Server heartbeat")
    field(DTYP, "OPCUA")
    field(INP,  "@$(SUBS) ns=2;s=Demo.Heartbeat")
    field(SCAN, "I/O Intr")
}
```

Then tell `make` to install the file into `db`. Open `opcuaDemoApp/Db/Makefile` in an editor and add a `DB +=` line for it below the comment `#DB += xxx.db`. The edited part of the file should read:

```text
# Create and install (or just install) into <top>/db
# databases, templates, substitutions like this
#DB += xxx.db
DB += opcuaDemo.db
```

Save the file, then check:

```text
grep '^DB' opcuaDemoApp/Db/Makefile
```

The output should be the line `DB += opcuaDemo.db`. The two server information templates need no line here: the startup script loads them from the opcua module (Step 6).

### Step 5: Build the IOC

Run from: `~/opcua-demo-ioc`. The build writes the IOC program and installs the database file:

```text
opcua-demo-ioc
├── bin
│   └── linux-x86_64
│       └── opcuaDemo     ◀ built
└── db
    └── opcuaDemo.db      ◀ installed
```

```text
make
ls bin/linux-x86_64 db
ldd bin/linux-x86_64/opcuaDemo | grep -E 'opcua|open62541'
```

`ls` should list the program `opcuaDemo` and the database file opcuaDemo.db. `ldd` should show where the IOC finds its two OPC UA libraries: `libopcua` in the opcua module's `lib/linux-x86_64` directory, and `libopen62541` where open62541 was installed. Neither should be reported as not found.

Module documentation: [Deployment Modes on Linux](https://epics-modules.github.io/opcua/reference/deployment_modes.html#linux), which explains where the IOC finds the open62541 library

### Step 6: Write the startup script

File: `iocBoot/iocopcuaDemo/st.cmd` (and `iocBoot/iocopcuaDemo/envPaths`, written by `make`, to check)

```text
opcua-demo-ioc
└── iocBoot
    └── iocopcuaDemo
        ├── envPaths   ◀ check only
        └── st.cmd     ◀ replace
```

Open `iocBoot/iocopcuaDemo/st.cmd`, the startup script made by `makeBaseApp.pl`, in an editor. Replace its whole content with the script below, which creates the session and subscription and loads the databases, and save it:

```text
#!../../bin/linux-x86_64/opcuaDemo

< envPaths

cd "${TOP}"

## Register all support components
dbLoadDatabase "dbd/opcuaDemo.dbd"
opcuaDemo_registerRecordDeviceDriver pdbbase

## OPC UA server to connect to: the simulation, or a PLC
epicsEnvSet("OPCUA_URL", "opc.tcp://localhost:4840")

## One session (connection) to the server, without OPC UA security,
## and one subscription that sends value changes every 500 ms
opcuaSession OPC1 $(OPCUA_URL) sec-mode=None
opcuaSubscription SUB1 OPC1 500

## Load record instances
dbLoadRecords("db/opcuaDemo.db", "P=DEMO:,SUBS=SUB1")

## Server information records, loaded straight from the opcua module
dbLoadRecords("$(OPCUA)/exampleTop/TemplateDbSup/AnyServerDb/opcuaServerInfo.template", "P=DEMO:,R=Server:,SESS=OPC1")
dbLoadRecords("$(OPCUA)/exampleTop/TemplateDbSup/AnyServerDb/opcuaServerStats.template", "P=DEMO:,R=Server:,SESS=OPC1,SUBS=SUB1")

cd "${TOP}/iocBoot/${IOC}"
iocInit
```

If the OPC UA server does not run on this host, change `localhost` in `OPCUA_URL` to the server's (or PLC's) address.&#32;

### Step 7: Run the IOC

Run from: `iocBoot/iocopcuaDemo`, the IOC's boot directory

```text
opcua-demo-ioc
└── iocBoot
    └── iocopcuaDemo
        └── st.cmd   ◀ run
```

```text
cd iocBoot/iocopcuaDemo
chmod +x st.cmd
./st.cmd
```

The IOC prints the commands it runs, then:

```text
OPC UA Client Device Support <opcua version> (-); using Open62541 Client API v<open62541 version>
iocRun: All initialization complete
OPC UA: Autoconnecting sessions
```

and shows the `epics>` prompt. List the records:

```text
dbl
```

`dbl` should list 15 records: the five `DEMO:` records and ten `DEMO:Server:` records. Leave the IOC running for the next steps.

### Step 8: Check the PVs from the command line

In a second terminal window:

```text
cainfo DEMO:Setpoint
caget -a DEMO:Temperature DEMO:Setpoint DEMO:HeaterOn DEMO:Status DEMO:Heartbeat
caget -a DEMO:Server:ServerState
```

`cainfo` should show `DEMO:Setpoint` as connected, with read and write access and data type `DBF_DOUBLE`. With no OPC UA server running, every `caget` line should end in `INVALID`: the status is `COMM` for most PVs and `UDF` for `DEMO:HeaterOn`. For example:

```text
DEMO:Temperature               2026-12-11 13:37:21.584831 0 COMM INVALID
DEMO:HeaterOn                  2026-12-11 13:37:21.584842 Off UDF INVALID
```

`INVALID` tells clients and operator screens that the value is not from the server. A `caput` still succeeds in the IOC, but nothing reaches the server while it is disconnected.

### Step 9: Use the OPC UA diagnostics

At the `epics>` prompt:

```text
help opcua*
opcuaShow OPC1 1
opcuaShow DEMO:Temperature 1
```

`help` lists the opcua commands. With no server running, `opcuaShow OPC1 1` should report `connect status=BadDisconnect` and `sessionState=Closed`, `items=15` and one subscription line for `SUB1` with `items=11`. `opcuaShow DEMO:Temperature 1` should show the node `ns=2;s=Demo.Temperature` with `state=down` and `status=BadServerNotConnected`.

Turn on the session's debug output for a few seconds to watch the connection attempts, then turn it off:

```text
opcuaOptions OPC1 debug=1
opcuaOptions OPC1 debug=0
```

Each attempt prints a few lines ending `OPC UA session OPC1: connect service failed with status BadDisconnect`, every few seconds. Type `exit` to stop the IOC.

Module documentation: [Start your IOC](https://epics-modules.github.io/opcua/tutorials/run_verify_ioc.html#start-your-ioc), which explains why to stop the IOC with exit or Ctrl-D rather than killing it

## Appendix B: Checks that need an OPC UA server

### Relevant tools

The IOC is one OPC UA client among several. When the IOC and the server do not talk, a second, independent OPC UA client shows which side the fault is on. The diagram shows the tools used in this tutorial and how they connect.

![Test setup: an OPC UA server (the Python simulator or a Siemens PLC configured in TIA Portal), the optional GUI and command-line OPC UA clients, the EPICS IOC, and the EPICS clients](images/opcua-test-architecture.png)

| Tool | What it is |
| --- | --- |
| [OPC UA server simulation](https://github.com/Observatory-Sciences/epics4nasa/tree/main/opcua-sim) | `opcua-sim.py`, a small Python OPC UA server built on asyncua. It serves the five demo nodes and stands in for the PLC. |
| [Siemens S7-1500 PLC](https://epics-modules.github.io/opcua/how-to/plc_configuration.html#configuring-the-opc-ua-server-on-a-siemens-s7-1500-series-plc) (example model) | The PLC's built-in OPC UA server, which the real IOC connects to. |
| [Siemens TIA Portal](https://www.siemens.com/tia-portal) | Siemens' engineering software. It programs the PLC and turns on and configures its OPC UA server, over Siemens' own link (S7comm-plus). |
| [UaExpert](https://www.unified-automation.com/products/development-tools/uaexpert.html) | A free graphical OPC UA client from Unified Automation (Windows, Linux): browse the server, read, write and watch nodes. |
| [Prosys OPC UA Browser](https://prosysopc.com/products/opc-ua-browser/) | A free graphical OPC UA client from Prosys, an alternative to UaExpert. |
| [asyncua ua* tools](https://github.com/FreeOpcUa/opcua-asyncio) | Command-line OPC UA clients installed with the asyncua Python package: `uadiscover`, `uabrowse`, `uaread`, `uasubscribe`, `uawrite`. They work over ssh, with no desktop. |
| [EPICS opcua module](https://github.com/epics-modules/opcua) | The IOC's OPC UA device support, built on the [open62541](https://www.open62541.org/) library. |

To find where a fault is, test each link in the chain from the IOC host, so the test takes the same network path as the IOC:

1. Read the node with an external client (`uaread` or UaExpert). If it reads, the server, the PLC and the network are fine: look at the IOC (server URL, NodeId, `sec-mode`, `opcuaShow`).
2. If the external client cannot connect either, the fault is on the server side: the simulation or the PLC's OPC UA server is not running, the URL or port 4840 is wrong, or a firewall blocks it. On the PLC, check the server settings in TIA Portal.
3. If it connects but the node is missing, the NodeId is wrong or the PLC does not publish that variable.
4. If `opcuaShow` shows the IOC connected but an EPICS client sees nothing, the fault is between the IOC and its clients (Channel Access or PV Access), not OPC UA.

### Run the OPC UA server simulation

The simulation is a small Python program that acts as the OPC UA server for these checks. It serves the five nodes in The demo process and its OPC UA nodes, in namespace 2, without security, and changes them like a simple heater: the temperature moves towards the setpoint while the heater is on and falls back to 20 degC when it is off, and the heartbeat counts up once a second. It is in the `opcua-sim` folder of the epics4nasa repository.

Copy (clone) the repository into your home directory, as `~/epics4nasa`. The repository is private: git asks for your GitHub user name and, as the password, a personal access token of a GitHub account that has access to the repository.

```text
cd ~
git clone https://github.com/Observatory-Sciences/epics4nasa.git
ls ~/epics4nasa/opcua-sim
```

`ls` should list `opcua-sim.py`, `pyproject.toml` and `uv.lock`.

Run the simulation on the same host as the IOC. The IOC's `OPCUA_URL`, `opc.tcp://localhost:4840`, then reaches it with no change to `st.cmd`.

The simulation runs with uv, a tool that installs Python programs and the packages they need. Install uv once, as your normal user (no `sudo`), with the command from the [uv installation guide](https://docs.astral.sh/uv/getting-started/installation/):

```text
curl -LsSf https://astral.sh/uv/install.sh | sh
```

Open a new terminal so that the shell finds `uv`, and check it:

```text
uv --version
```

The output should be one line: `uv` followed by its version number.

In that terminal, start the simulation:

```text
cd ~/epics4nasa/opcua-sim
uv run opcua-sim.py
```

The first time, uv creates a Python environment in `opcua-sim/.venv` and installs the packages the simulation needs, which takes a few seconds. The simulation then prints:

```text
No signing policy available, user certificate cannot get verified
No encrypting policy available, password may get transferred in plaintext
Serving on opc.tcp://0.0.0.0:4840 (namespace index 2)
Setpoint=50.0 HeaterOn=False
```

each line starting with the date and time. The first two lines are warnings that the server runs without security, as this demo intends. The simulation prints a new `Setpoint=... HeaterOn=...` line whenever a client changes either value. Leave it running in this terminal; Ctrl+C stops it.

Start the IOC in another terminal, as in Step 7. If the IOC is already running, leave it: it retries every few seconds and connects by itself. Within a few seconds it prints:

```text
OPC UA session OPC1: connected as 'Anonymous' with security level 0 (mode=None; policy=None)
OPC UA session OPC1: WARNING - this session uses *** NO SECURITY ***
```

### Checks

With the simulation and the IOC running, work through these checks in order. Run the `caget`, `caput` and `camonitor` commands in a terminal of their own, as in Step 8.

Some checks read or change a value on the server directly, without going through the IOC. The simulation comes with two small tools for that, `uaread` and `uawrite`. Run them from a fourth terminal in `~/epics4nasa/opcua-sim`, for example:

```text
cd ~/epics4nasa/opcua-sim
uv run uaread -n "ns=2;s=Demo.Setpoint"
```

They connect to `opc.tcp://localhost:4840`. Each prints a warning first, `Requested session timeout to be 3600000ms, got 600000ms instead`, which you can ignore; the line after it is the value.

| Check | Command | Expected result |
| --- | --- | --- |
| Session connects | `opcuaShow OPC1` at the `epics>` prompt | `connect status=Good`, `sessionState=Activated` |
| Outputs start from the server | `caget DEMO:Setpoint DEMO:HeaterOn` straight after starting the IOC | `50` and `Off`: the simulation's starting values, read from the server (`bini=read`) |
| Server PVs | `caget -a DEMO:Server:ServerState DEMO:Server:ProductName` | `Running` and `FreeOpcUa Python Server`, with no alarm |
| Values arrive | `camonitor DEMO:Heartbeat DEMO:Temperature`, then Ctrl+C to stop it | `DEMO:Heartbeat` counts up once a second, with no `INVALID` severity. `DEMO:Temperature` shows one value, `20`, because it only changes while the heater is on |
| Writes reach the server | `caput DEMO:Setpoint 42.5`, then `uv run uaread -n "ns=2;s=Demo.Setpoint"` | `uaread` prints `42.5`, and the simulation prints `Setpoint=42.5 HeaterOn=False` |
| Write limits | `caput DEMO:Setpoint 120`, then `uv run uaread -n "ns=2;s=Demo.Setpoint"` | `caput` shows `New : DEMO:Setpoint 80`, and `uaread` prints `80.0` |
| The heater runs | `caput DEMO:Setpoint 30`, `caput DEMO:HeaterOn On`, then `camonitor DEMO:Temperature DEMO:Status` | `DEMO:Status` reads `Heating` and the temperature rises from 20. After about 30 s it is close to 30 and `DEMO:Status` reads `At setpoint` |
| Server-side changes update outputs | `uv run uawrite -n "ns=2;s=Demo.HeaterOn" -t bool false` | The simulation prints `HeaterOn=False`, `caget DEMO:HeaterOn` reads `Off`, and `DEMO:Status` reads `Off` |
| State alarm | Not possible with the simulation: it never sets `Demo.Status` to 3 (Fault) | With a PLC that can report a fault: `DEMO:Status` reads `Fault` with `MAJOR` severity |
| Connection loss and recovery | Stop the simulation with Ctrl+C, wait 10 s, then start it again with `uv run opcua-sim.py` | All OPC UA PVs go to `COMM INVALID`. A few seconds after the restart, the IOC prints `OPC UA session OPC1: connected` and the PVs recover. The simulation starts again from its starting values, so `DEMO:Setpoint` and `DEMO:HeaterOn` read `50` and `Off` |

Also to settle once the PLC is known:

- The server's address as seen from the IOC host, which sets `OPCUA_URL`.
- The PLC's NodeIds and limits, for Pointing the IOC at a PLC.

Module documentation: [Use a GUI Client](https://epics-modules.github.io/opcua/tutorials/run_verify_ioc.html#use-a-gui-client) · [Using UaExpert](https://epics-modules.github.io/opcua/how-to/debugging.html#using-uaexpert-external-tool), for reading and changing values on the server side of these checks
