# EPICS Archiver Appliance: Installation, Configuration and Verification

Dec 18, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 18 December 2026 | Initial draft for discussion. Commands not yet tested |
| 0.2 | 18 December 2026 | One Tomcat per web app, as the archiver documentation recommends. Bootstrap scripts for the Tomcat instances and the configuration database. |
| 0.3 | 18 December 2026 | Retested from scratch on the test workstation. Checksum check for the download, notes on harmless warnings, corrected checks and references. mgmt closes its database connections when it stops, and the database script no longer writes the password into a comment. |
| 0.4 | 19 December 2026 | Phoebus’s archiver settings come from the site settings file in the epics4nasa repository, with a workaround for archiver issue #566. Troubleshooting row for that fault |

## Introduction

The EPICS Archiver Appliance records the values of selected PVs over time and serves that history to clients such as the Phoebus Data Browser. This report installs release 2.5.0 on one Ubuntu 24.04 host, runs it as systemd services under the `epics` account, and checks that it archives the PVs of the OPC UA demo IOC.

- Purpose: a repeatable archiver installation that the facility’s engineers can rebuild, upgrade and operate.
- Prerequisites: a host prepared with the EPICS Host Configuration Design, Appendix A, which creates the `epics` service account (UID 2001, no login shell, no home directory), `/opt/epics` and `/etc/profile.d/epics.sh`. For the checks in Appendix B, the demo IOC from the OPC UA Demo IOC tutorial must be running with its OPC UA server simulation or PLC, on this host or on the same LAN. This report does not repeat how to build and run it.
- Reader: an engineer (a member of the `engineers` group). Steps that change the operating system use `sudo`.

The archiver is developed by the EPICS community on GitHub ([archiver-appliance/epicsarchiverap](https://github.com/archiver-appliance/epicsarchiverap)); the documentation for this release is at [epicsarchiver.readthedocs.io/en/2.5.0](https://epicsarchiver.readthedocs.io/en/2.5.0/).

In scope:

- One archiver appliance on one host: Java, Tomcat, the MariaDB configuration database, the four archiver web apps and their configuration.
- The systemd units that start the archiver at boot as `epics`, and the commands to operate it.
- Adding PVs to the archive with the web pages and `curl`, and plotting their history in Phoebus.

Out of scope:

- A cluster of several appliances, a failover pair, and load-balanced retrieval.
- Tuning for thousands of PVs, a separate data disk and backups of the archived data (to agree once the PV count and retention time are known).
- Building the archiver from source.

## What gets installed

Archiver Appliance 2.5.0 runs in four Apache Tomcat 10.1 servers, one per web app, on Java 25, with its PV configuration in a local MariaDB database. Java, Tomcat and MariaDB are Ubuntu packages that apt keeps up to date; only the archiver itself comes from a release archive. Nothing is built from source.

| Component | Version | Location | Source |
| --- | --- | --- | --- |
| Archiver Appliance | 2.5.0 (released 5 October 2026) | `/opt/epics/extensions/archappl` | `archappl_v2.5.0.tar.gz`, about 774 MB, from the [2.5.0 release on GitHub](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0) |
| Apache Tomcat | 10.1 | `/usr/share/tomcat10` | OS packages `tomcat10-common` (the program) and `tomcat10-user` (default configuration files) |
| Java Development Kit | 25 | `/usr/lib/jvm/java-25-openjdk-amd64` | OS package `openjdk-25-jdk-headless` |
| MariaDB server | 10.11 | OS service `mariadb`, data in `/var/lib/mysql` | OS package `mariadb-server` |
| systemd units |  | `/etc/systemd/system`: `archappl@.service`, `archappl.target` and the folders `archappl@engine.service.d`, `archappl@etl.service.d` and `archappl@retrieval.service.d` | Folder `archiver-appliance` in the epics4nasa repository |
| Archived data |  | `/var/lib/archappl/sts`, `mts` and `lts` | Created by systemd at service start, owned by `epics` |
| Tomcat scratch space |  | `/var/cache/archappl/<web app>/temp` and `work` | Created by systemd at service start, owned by `epics` |

Version choices:

- Java 25: release 2.5.0 makes Java 25 the lowest supported version ([release notes](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0)), and it needs the JDK, not only the runtime ([System requirements](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/system-requirements.html)). Ubuntu 24.04 ships OpenJDK 25 in its updates. The host’s default `java` stays at 21 for Phoebus; the archiver finds Java 25 through `JAVA_HOME` in its unit file.
- Tomcat 10.1: the archiver documentation asks for Tomcat 11.0.12 or later, but Ubuntu 24.04 packages only Tomcat 10.1. Tomcat 10.1 has the same Jakarta Servlet API as Tomcat 11, apart from a few additions in 11 ([Which version](https://tomcat.apache.org/whichversion.html)). The 2.5.0 source uses none of those additions and no Tomcat classes of its own, so the archiver runs on Tomcat 10.1, and Tomcat stays an Ubuntu package that apt keeps up to date. The archiver project does not test this combination itself; Keeping it up to date says what to do if a later release needs Tomcat 11.
- Only the Tomcat program and its default configuration files are installed, not Ubuntu’s package `tomcat10`. That package adds a separate Tomcat service on port 8080 under its own `tomcat` account, which the archiver does not use.
- MariaDB: the archiver keeps each PV’s archiving settings in a MySQL-compatible database by default ([MySQL setup](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/mysql-setup.html)). MariaDB is Ubuntu’s packaged MySQL-compatible server and is what the archiver’s own Docker images use. The release already contains the MariaDB JDBC driver.

The archiver directory holds only the archiver’s code and configuration: one Tomcat instance directory (`CATALINA_BASE`) per web app, and the archiver configuration that the four share:

```text
/usr/share/tomcat10/         Tomcat 10.1 from Ubuntu's packages (CATALINA_HOME)

/opt/epics/extensions/
└── archappl/
    ├── conf/                shared by all four web apps: appliances.xml,
    │                        policies.py, log4j2.xml, logging.properties
    ├── mgmt/                mgmt's Tomcat instance (CATALINA_BASE), port 17665
    │   ├── conf/            Tomcat configuration: server.xml, context.xml, ...
    │   ├── lib/             the MariaDB JDBC driver
    │   ├── webapps/mgmt/    the mgmt web app, unpacked
    │   ├── temp -> /var/cache/archappl/mgmt/temp
    │   └── work -> /var/cache/archappl/mgmt/work
    ├── engine/              engine's Tomcat instance, port 17666
    ├── etl/                 etl's Tomcat instance, port 17667
    └── retrieval/           retrieval's Tomcat instance, port 17668
```

Layout and working practice:

- The archiver is an extension, so it follows the host configuration design: engineers install and change it as themselves, without `sudo`, and the `epics` account can only read it.
- `epics` writes only to `/var/lib/archappl` (archived data) and `/var/cache/archappl` (Tomcat scratch space). systemd creates both, owned by `epics`, each time the services start.
- engine, etl and retrieval have the same layout as mgmt, with an empty `lib`. Only mgmt uses the configuration database, so only `mgmt/conf/context.xml` holds the database password, and only engineers and `epics` can read it.
- Each of the four web apps runs in its own Tomcat, as the archiver’s documentation recommends for production systems ([Architecture](https://epicsarchiver.readthedocs.io/en/2.5.0/maintainer/architecture.html)). This lets systemd stop mgmt last, so that the other three still reach it while they stop, and it spreads the load over four Java processes. The stored data does not depend on this choice.

## How it works

The archiver is four Java web apps, each in its own Tomcat server, started by systemd as the `epics` account. The engine collects samples from the IOCs, the ETL moves them through three stores on local disk, and clients read the history back through the retrieval app.

![archappl.target runs mgmt (HTTP 17665, Hazelcast 16670), engine (17666), etl (17667) and retrieval (17668), each in its own Tomcat, as user epics. Engine, etl and retrieval join mgmt's Hazelcast cluster on TCP 16670; mgmt controls the engine over HTTP 17666 and stores PV settings in MariaDB over JDBC 3306; retrieval fetches the newest samples from the engine over HTTP 17666. Engineers use mgmt over HTTP 17665, Phoebus reads history from retrieval over HTTP 17668, and the engine monitors the demo IOC over Channel Access 5064. The engine writes STS, etl moves data to MTS and LTS, and retrieval reads all three under /var/lib/archappl](images/archiver-architecture.png)

*The four web apps and how they connect. Arrows point from client to server; each label gives the protocol and the server’s port.*

Engineers add PVs through the mgmt web pages or its API; mgmt keeps each PV’s settings in MariaDB, so they survive a restart. The engine connects to each archived PV over Channel Access (or PV Access, for names that start with `pva://`) and writes its samples to the short-term store. ETL then moves older data to the medium-term and long-term stores, and retrieval reads all three to answer clients such as the Phoebus Data Browser ([Architecture](https://github.com/archiver-appliance/epicsarchiverap/blob/2.5.0/ARCHITECTURE.md)).

The four web apps share each PV’s settings through Hazelcast, a clustering library. mgmt runs the cluster member, which holds the settings in memory; engine, ETL and retrieval connect to it as clients. So mgmt starts first and stops last: while the others stop, the engine still writes its last samples and ETL moves the short-term store into the medium-term store.

## Configuration

The archiver takes its settings from environment variables in its systemd unit, the archiver files in `conf` that the four web apps share, and Tomcat’s own files in each web app’s instance directory. Each PV’s archiving settings are then stored in MariaDB when the PV is added.

Environment variables, set in `archappl@.service` for all four web apps ([Environment variables](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/env-vars.html)):

| Variable | Value | Purpose |
| --- | --- | --- |
| `ARCHAPPL_APPLIANCES` | `/opt/epics/extensions/archappl/conf/appliances.xml` | The appliances in the cluster: here one |
| `ARCHAPPL_MYIDENTITY` | `appliance0` | Which entry in `appliances.xml` is this host |
| `ARCHAPPL_POLICIES` | `/opt/epics/extensions/archappl/conf/policies.py` | The policy script that decides how a new PV is archived |
| `ARCHAPPL_SHORT_TERM_FOLDER` | `/var/lib/archappl/sts` | Short-term store (STS) |
| `ARCHAPPL_MEDIUM_TERM_FOLDER` | `/var/lib/archappl/mts` | Medium-term store (MTS) |
| `ARCHAPPL_LONG_TERM_FOLDER` | `/var/lib/archappl/lts` | Long-term store (LTS) |
| `EPICS_CA_AUTO_ADDR_LIST`, `EPICS_PVA_AUTO_ADDR_LIST` | `YES` | Search for PVs by broadcast, as in `/etc/profile.d/epics.sh`, which services do not read. `EPICS_CA_ADDR_LIST` stays unset |
| `JAVA_HOME` | `/usr/lib/jvm/java-25-openjdk-amd64` | The Java that runs Tomcat |
| `CATALINA_HOME`, `CATALINA_BASE` | `/usr/share/tomcat10`, `/opt/epics/extensions/archappl/%i` | Tomcat’s program and the web app’s instance directory. systemd replaces `%i` with the web app’s name, such as `engine` |
| `JAVA_OPTS` | `-XX:+UseG1GC -Xms256M -Xmx1G -XX:+ExitOnOutOfMemoryError -ea` | Java memory for each web app: starts with 256 MB, grows to at most 1 GB. Give the engine more if many PVs are archived (Service deployment). If Java runs out of memory it exits, and systemd restarts it |

Files:

| File | Contents |
| --- | --- |
| `conf/appliances.xml` | One appliance, `appliance0`, with the URLs of its four web apps: mgmt on port 17665, engine 17666, etl 17667 and retrieval 17668. `data_retrieval_url` uses the host’s name, because clients on other hosts and web browsers use it to fetch data |
| `conf/policies.py` | The policy script shipped in the release, kept in the epics4nasa repository so that site-specific policies can be added there. Unchanged so far (see Storage and policies) |
| `conf/log4j2.xml` | The archiver’s log levels: errors, plus start-up and configuration messages. The unit points the archiver at this file with the Java option `-Dlog4j2.configurationFile`; without it, each web app uses its own built-in settings |
| `conf/logging.properties` | Tomcat’s own messages go to the console, which systemd sends to journald. The unit points the four Tomcats at this file with `LOGGING_CONFIG` |
| `<web app>/conf/server.xml` | The Tomcat’s single HTTP port and its web app directory. The four files differ only in the port. The shutdown port is disabled because systemd stops Tomcat |
| `mgmt/conf/context.xml` | The connection pool `jdbc/archappl` to the MariaDB database `archappl`, with its user and password. The archiver requires this pool name. Only mgmt uses the database; the other three keep Tomcat’s default `context.xml` |

The archiver’s web pages and its `/mgmt/bpl` management interface have no login. Anyone who can reach ports 17665 to 17668 can add, pause and delete PVs, so these ports must only be reachable from the isolated EPICS LAN. The archiver also listens on every network interface on port 16670, where its web apps talk to each other, and on port 5075, its own PV Access server; keep these off other networks too.

### Storage and policies

The archiver writes each PV’s samples into three stores, and its ETL process (extract, transform, load) moves data from one to the next as it ages ([Storage](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/storage.html)). The stores and file sizes below come from the default `policies.py`:

| Store | Folder | One file per PV holds | Data moves on |
| --- | --- | --- | --- |
| STS | `/var/lib/archappl/sts` | One hour | To the MTS once the hour is over |
| MTS | `/var/lib/archappl/mts` | One day | To the LTS, a day at a time, once it holds more than two days |
| LTS | `/var/lib/archappl/lts` | One year | Kept: nothing deletes it |

The files are organised by PV name: the data of `DEMO:Temperature` for 2026 is in `/var/lib/archappl/lts/DEMO/Temperature:2026.pb`. The LTS grows for as long as PVs are archived, so its disk use must be watched until a retention time is agreed.

Large installations put the STS on a RAM disk to save disk writes. Here all three stores are on disk, so a power cut loses at most the samples the archiver had not yet written, not the last hour. On a normal stop the engine writes the samples it still holds, and ETL moves the STS into the MTS before it exits.

When a PV is added, the archiver watches it for a few minutes to measure its update rate, then runs `policies.py` to choose how to archive it ([Policies](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/policies.html)). The default policy archives every PV in `MONITOR` mode with a sampling period of 1 second, through all three stores, and for `ai`, `ao`, `longin` and some other record types also archives the alarm and display limit fields, such as `HIHI` and `HOPR`. The choice is stored with the PV: a later change to `policies.py` applies only to PVs added after it.

## Service deployment

The archiver runs as four systemd services under the `epics` account, one per web app, as IOCs do in the host configuration design: `archappl@mgmt`, `archappl@engine`, `archappl@etl` and `archappl@retrieval`. All four come from one template unit, `archappl@.service`, in which systemd replaces `%i` with the web app’s name. The target `archappl.target` groups them: engineers start, stop, restart, enable and disable the archiver through it. systemd starts the four at boot after MariaDB, restarts one that fails, and journald keeps their output. The files are in the folder `archiver-appliance` of the epics4nasa repository and are installed in `/etc/systemd/system` (Appendix A, Step 5).

engine, etl and retrieval each have a small drop-in file, such as `archappl@engine.service.d/after-mgmt.conf`, that makes them start after mgmt and stop before it, and stop or restart with it. A stop then takes about a second, and loses no samples. This setting cannot go in the template: there it would also apply to mgmt itself, and systemd would warn about it.

| Unit setting | Value | Why |
| --- | --- | --- |
| `User`, `Group` | `epics` | The service account, which can read the archiver but not change it |
| `PartOf`, `After` | `archappl.target` | Stopping or restarting the target stops or restarts each web app. After: the target’s stop waits until all four have stopped, which needs `DefaultDependencies=no` in `archappl.target` |
| `Requires`, `After` (drop-ins of engine, etl and retrieval) | `archappl@mgmt.service` | Start after mgmt and stop before it, so that they reach the cluster member until they have stopped |
| `Wants`, `After` | `mariadb.service` | mgmt reads the PV configuration from MariaDB at start-up. Wants rather than Requires, so a MariaDB restart (such as a security update) does not also restart the archiver; its connection pool reconnects by itself |
| `Environment` | See Configuration | Services do not read `/etc/profile.d`, so every setting is in the unit |
| `StateDirectory` | `archappl`, `archappl/sts`, `archappl/mts`, `archappl/lts` | systemd creates `/var/lib/archappl` and the three store folders, owned by `epics`, shared by the four web apps |
| `CacheDirectory` | `archappl/%i`, `archappl/%i/temp`, `archappl/%i/work` | The same for each Tomcat’s scratch space in `/var/cache/archappl/<web app>` |
| `ExecStart` | `/usr/share/tomcat10/bin/catalina.sh run` | Runs Tomcat in the foreground, so systemd watches the Java process and journald gets its output |
| `SuccessExitStatus` | `143` | Java exits with 143 after a normal stop, which is not a failure |
| `TimeoutStopSec` | `180` | Time for the engine to write its buffers and ETL to move the STS into the MTS before systemd kills them. A stop normally takes about a second |
| `Restart`, `RestartSec` | `on-failure`, `30` | Restart after a crash, 30 seconds later |

The unit file also sets a few smaller things, each explained by a comment next to it: `NoNewPrivileges` (the archiver can never gain privileges), `WorkingDirectory` (the web app’s scratch space, as `epics` cannot write to `/`), `LogRateLimitIntervalSec=0` (journald keeps every line, even at debug level), `UMASK` (engineers can read the archived data), `LOGGING_CONFIG` (use `conf/logging.properties`), `CATALINA_OPTS` (use `conf/log4j2.xml`, and no usage reports from the Hazelcast library) and `ExecStartPre=/usr/bin/env` (the journal shows the environment the service started with). `ProtectSystem`, `ProtectHome`, `PrivateTmp` and `PrivateDevices` put the archiver in a sandbox: it can write only to `/var/lib/archappl` and `/var/cache/archappl`, and cannot see home directories, other services’ temporary files or hardware devices.

Everyday commands:

| Task | Command |
| --- | --- |
| Status of the four web apps, and their last log lines | `systemctl status 'archappl@*'` |
| Follow the log of all four | `journalctl -u 'archappl@*' -f` |
| Log of one web app since the host started | `journalctl -u archappl@engine -b` |
| Stop, start, restart | `sudo systemctl stop archappl.target`, `sudo systemctl start archappl.target`, `sudo systemctl restart archappl.target` |
| Start at boot, or not | `sudo systemctl enable archappl.target`, `sudo systemctl disable archappl.target` |
| After editing a unit file | `sudo systemctl daemon-reload`, then restart |
| Give one web app more memory, such as the engine | `sudo systemctl edit archappl@engine`; in the editor, under `[Service]`, add a line `Environment="JAVA_OPTS=-XX:+UseG1GC -Xms1G -Xmx4G -XX:+ExitOnOutOfMemoryError -ea"`; then restart |

A start takes about 40 seconds: the services show as active at once, but the archiver only answers requests once all four web apps are up and the mgmt log shows `All components in this appliance have started up`. Until then its management interface answers with HTTP error 500 and logs `We do not let the actions complete until all the components have started up`. A stop takes about a second; `systemctl stop` returns once all four have stopped.

Changes to the archiver’s own files in `/opt/epics/extensions/archappl` (configuration, a new release) are made by engineers without `sudo`, followed by a restart of `archappl.target`. The archived data in `/var/lib/archappl` belongs to `epics`; engineers only read it. The unit sets UMASK=0022 for this: without it, Tomcat’s start script makes every file the archiver writes readable by epics alone.

## Keeping it up to date

apt keeps Java 25, Tomcat 10.1 and MariaDB up to date, and Ubuntu’s unattended upgrades install their security updates every day. Only the archiver comes from a release archive, so nothing updates it: engineers upgrade it by hand.

| Component | Updated by | What engineers do |
| --- | --- | --- |
| Java 25 (`openjdk-25-jdk-headless`) | apt, automatically for security updates | Restart `archappl.target` after a Java update, at a convenient time. The running archiver keeps using the old Java files until it restarts, which can cause odd failures. `/var/log/apt/history.log` shows what apt installed and when |
| Tomcat 10.1 (`tomcat10-common`, `libtomcat10-java`) | apt, automatically for security updates | Restart `archappl.target` after a Tomcat update, as after a Java update |
| MariaDB (`mariadb-server`) | apt, automatically for security updates | Nothing. The archiver keeps running while MariaDB restarts and reconnects to it afterwards |
| Default `java` (Java 21, for Phoebus) | Set by hand with `update-alternatives` (Appendix A, Step 1) | Nothing: the setting survives updates. After installing any other Java, check that `java -version` still prints 21 |
| Archiver Appliance | Nobody | Follow the [archiver’s releases on GitHub](https://github.com/archiver-appliance/epicsarchiverap/releases) and upgrade as in Upgrading. The libraries inside the archiver, such as its database driver, are only updated by a new archiver release |

Two limits to keep in mind:

- `openjdk-25-jdk-headless`, the Tomcat 10 packages and `mariadb-server` are in Ubuntu’s `universe` section. Their security updates come from the Ubuntu community, without the guaranteed support that Canonical gives packages in `main` (such as Java 21) or through Ubuntu Pro.
- A future archiver release may need a newer Java or Tomcat than Ubuntu 24.04 offers, as 2.5.0 moved to Java 25. Check the release notes against `apt-cache policy` before planning an upgrade. If a release needs Tomcat 11, unpack Tomcat 11 from [Apache’s release archive](https://archive.apache.org/dist/tomcat/tomcat-11/) under `/opt/epics/extensions` and point `CATALINA_HOME` and `ExecStart` in the unit file at it. The archiver’s instance directories stay as they are, but Tomcat 11 then gets no updates from apt: check the [Tomcat 11 security page](https://tomcat.apache.org/security-11.html) about once a month.

## Upgrading

An archiver upgrade replaces the four web apps and keeps the configuration, the database and the archived data. Read the new release’s notes first: a release can raise the Java or Tomcat version it needs, as 2.5.0 did, or change the database tables.

- Download and unpack the new release as in Appendix A, Step 2, into a new folder such as `~/downloads/archappl-<version>`.
- Stop the archiver: `sudo systemctl stop archappl.target`. The command returns once all four web apps have stopped.
- In each of the four instance directories under `/opt/epics/extensions/archappl` (`mgmt`, `engine`, `etl` and `retrieval`), move `webapps` aside as `webapps-<old version>` and unpack the new web app into a new `webapps/<web app>`, with the same `mkdir` and `jar` commands as the script bootstrap-archiver-tomcat.sh (Appendix A, Step 3). Replace the MariaDB driver in `mgmt/lib` with the one in the new mgmt web app.
- Compare the new release’s `policies.py` with `conf/policies.py` and take over any changes the release notes call for, both there and in the repository’s copy in archiver-appliance/conf.
- Make the new files readable: in `/opt/epics/extensions/archappl`, run `chmod -R u+rwX,g+rwX,o+rX */webapps mgmt/lib` (not the whole directory, which would make `mgmt/conf/context.xml` and its password readable by everyone again). Start the archiver with `sudo systemctl start archappl.target`, and check it as in Appendix A, Step 6.
- When the new release works, delete the four `webapps-<old version>` folders.

Java and Tomcat are upgraded by apt with the rest of the host (Keeping it up to date). Nothing in `archappl` changes; restart `archappl.target` afterwards.

## Troubleshooting

Start with the log: `journalctl -u 'archappl@*' -b`, or `journalctl -u archappl@mgmt -b` for one web app. The archiver logs errors and its start-up steps there.

| Symptom | Likely cause | Check |
| --- | --- | --- |
| A service stops at once, the log shows `UnsupportedClassVersionError` | Tomcat runs on a Java older than 25 | `JAVA_HOME` in the unit file, and that `/usr/lib/jvm/java-25-openjdk-amd64` exists |
| The log shows `NoSuchMethodError` or `ClassNotFoundException` for a `jakarta.` class | The archiver release uses a Tomcat 11 feature that Tomcat 10.1 lacks | The release notes. Install Tomcat 11 as in Keeping it up to date |
| The mgmt log shows errors about `jdbc/archappl`, or `Access denied for user 'archappl'` | MariaDB is not running, or the password in `mgmt/conf/context.xml` is wrong | `systemctl status mariadb`, and log in with `mariadb --user=archappl -p archappl` |
| The mgmt log shows `ClassNotFoundException: org.mariadb.jdbc.Driver` | The driver is missing from `mgmt/lib` | Appendix A, Step 3 |
| The log shows `Permission denied` | `epics` cannot read a file, or the `temp` and `work` links are missing | `sudo -u epics head -1 <file>`, and `ls -l /opt/epics/extensions/archappl/*` |
| The log shows `Address already in use` | Another program uses one of the ports 17665 to 17668 or 16670, such as a quick-start archiver | `sudo ss -ltnp` and look for those ports |
| A stop or restart takes two minutes, and the log shows `HazelcastInstanceNotActiveException` or `OperationTimeoutException` | mgmt stopped before the other web apps: a drop-in file is missing, or mgmt was stopped alone by some other means | `ls /etc/systemd/system/archappl@*.service.d`, and stop the archiver through `archappl.target` |
| `curl` to port 17665 fails, or returns HTTP error 500, for about 40 seconds after a start | The archiver is still starting | Wait for `All components in this appliance have started up` in the log |
| A PV stays in `Initial sampling` | The archiver cannot connect to the PV | `caget` the PV on the archiver host. The archiver searches the same way, with the EPICS settings in its unit file |
| The Data Browser shows no archived data | The archiver’s URLs are missing from Phoebus’s `settings.ini`, or the PV is not archived yet | Appendix B, Steps 3 and 7 |
| Plotting a PV logs `java.lang.ArithmeticException: / by zero` in the retrieval web app’s log and `InvalidProtocolBufferException` in Phoebus’s log | Phoebus’s `settings.ini` lacks the workaround for archiver issue #566 | Appendix B, Step 7 |
| The disk fills up | The long-term store keeps all data | `du -sh /var/lib/archappl/*` |
| The log shows `Read-only file system` | The archiver tried to write outside `/var/lib/archappl` and `/var/cache/archappl`, which the unit’s sandbox (`ProtectSystem=strict`) does not allow | The path in the message. Report it before loosening the sandbox |
| An array PV (a waveform) never connects or stores no samples, while short PVs work | The array is larger than Channel Access accepts by default, 16384 bytes (about 2000 numbers) | Add `Environment=EPICS_CA_MAX_ARRAY_BYTES=<bytes>` to the unit file, at least the IOC’s own value, then `sudo systemctl daemon-reload` and restart |

## Appendix A: Installation tutorial

Step by step, the commands that install the archiver on a host prepared with the EPICS Host Configuration Design, Appendix A. Run them in the order given, as an engineer (a member of the `engineers` group), in one terminal.

The configuration files and systemd units come ready-made from the folder `archiver-appliance` of the epics4nasa repository. The commands expect a copy of the repository in your home directory, `~/epics4nasa`. Edit files with a text editor, such as `vi`.

### Step 1: Install Java 25, Tomcat and MariaDB

```text
sudo apt update
sudo apt install openjdk-25-jdk-headless tomcat10-common tomcat10-user mariadb-server jq
```

`tomcat10-common` installs the Tomcat program in `/usr/share/tomcat10`, and `tomcat10-user` the default configuration files for a Tomcat instance in `/usr/share/tomcat10/skel`. Do not install the package `tomcat10`: it starts a second, separate Tomcat on port 8080. jq prints the archiver’s JSON replies in a readable form.

Check the new Java and Tomcat, and that MariaDB is running:

```text
/usr/lib/jvm/java-25-openjdk-amd64/bin/java -version
/usr/share/tomcat10/bin/version.sh
systemctl is-active mariadb
```

`java -version` should print `openjdk version "25.0.` followed by the update number. `version.sh` should print `Server version:` followed by `Apache Tomcat/10.1.` and the update number. It runs on the host’s default `java`, which is now Java 25, so it also prints four `WARNING` lines about a restricted method called by Tomcat: Java 25 notices, which are harmless. `systemctl` should print `active`: the Ubuntu package starts MariaDB and enables it at boot.

Installing Java 25 makes it the host’s default `java`, because Ubuntu picks the newest Java installed. Phoebus and everything else on the host stay on Java 21, so set the default back and check it:

```text
sudo update-alternatives --set java /usr/lib/jvm/java-21-openjdk-amd64/bin/java
java -version
```

`java -version` should print `openjdk version "21.0.`.

Only `java` goes back to 21. The other Java tools, such as `jar` and `keytool`, stay on Java 25; nothing on the host needs them at 21.

### Step 2: Download the archiver

Download the release archive, about 774 MB, into `~/downloads/archappl-2.5.0`:

```text
mkdir -p ~/downloads/archappl-2.5.0
cd ~/downloads/archappl-2.5.0
curl -L -O https://github.com/archiver-appliance/epicsarchiverap/releases/download/2.5.0/archappl_v2.5.0.tar.gz
```

Check that the download is complete and unchanged:

```text
sha256sum archappl_v2.5.0.tar.gz
```

`sha256sum` should print `32454b95bf7073ac385849c7f0f090ba04e9a1cf9d1c756dd150cb298b23ac76`, the checksum that the release page on GitHub shows for the file. Unpack the archive here; it unpacks into the current directory:

```text
tar -xzf archappl_v2.5.0.tar.gz
ls
```

`ls` should list, among others, `engine.war`, `etl.war`, `mgmt.war`, `retrieval.war`, `install_scripts`, `quickstart.sh` and `LICENSE`. Each `.war` file (web application archive) is one of the archiver’s four web apps.

### Step 3: Create the archiver’s Tomcat instances and configuration

The script `bootstrap-archiver-tomcat.sh`, in the folder `archiver-appliance` of the epics4nasa repository, creates the archiver directory, `/opt/epics/extensions/archappl`. Comments at the top of the script explain each part. For each of the four web apps it creates a Tomcat instance directory (`CATALINA_BASE`) named after it, with these folders:

- `conf`: Tomcat’s default configuration from `tomcat10-user`, with the repository’s `server.xml` (and, for mgmt, `context.xml`) copied over it. The default `logging.properties` is removed, because the four Tomcats share one.
- `lib`: empty, except for mgmt’s, which gets the MariaDB JDBC driver from the mgmt web app. Only mgmt uses the configuration database.
- `webapps/<web app>`: the web app, unpacked from its `.war` file with the `jar` tool from Java 25.
- `temp` and `work`: links to the scratch space that systemd creates for each web app in `/var/cache/archappl`, because `epics` cannot write to the instance directory.

The script also fills `conf`, which the four web apps share, from the repository. Last, it lets other engineers change every file and `epics` read them. It stops without changing anything if the archiver directory already exists, so it cannot overwrite a configured archiver.

The folder `archiver-appliance` holds the configuration files laid out as they belong in `/opt/epics/extensions/archappl`, the two bootstrap scripts, and the systemd files for Step 5:

```text
archiver-appliance/
├── conf/
│   ├── appliances.xml
│   ├── policies.py
│   ├── log4j2.xml
│   └── logging.properties
├── mgmt/conf/
│   ├── context.xml
│   └── server.xml
├── engine/conf/server.xml
├── etl/conf/server.xml
├── retrieval/conf/server.xml
├── bootstrap-archiver-tomcat.sh              this step
├── bootstrap-mariadb.sh                      Step 4
├── archappl@.service                         systemd files, installed in Step 5
├── archappl.target
└── archappl@{engine,etl,retrieval}.service.d/
```

| File | What it is for |
| --- | --- |
| `conf/appliances.xml` | The archiver cluster: one appliance, `appliance0`, with the URLs of its four web apps and the port where they talk to each other |
| `conf/policies.py` | The policy script that sets how often each PV is sampled and how long each store keeps its data. The release’s own script, unchanged so far: site-specific policies go here |
| `conf/log4j2.xml` | The archiver’s own log levels: errors, plus its start-up messages |
| `conf/logging.properties` | Sends the Tomcats’ own messages to the console, which journald records. Shared by the four Tomcats |
| `mgmt/conf/server.xml` | mgmt’s Tomcat: one HTTP port, 17665, and its web app directory |
| `engine/conf/server.xml`, `etl/conf/server.xml`, `retrieval/conf/server.xml` | The same for the other three Tomcats, on ports 17666, 17667 and 17668 |
| `mgmt/conf/context.xml` | The connection pool to the MariaDB database, for mgmt only. Its password is filled in in Step 4 |

Run the script with the release folder from Step 2, then list what it made:

```text
cd ~/epics4nasa/archiver-appliance
./bootstrap-archiver-tomcat.sh ~/downloads/archappl-2.5.0
cd /opt/epics/extensions/archappl
ls -d */webapps/*
ls conf mgmt/lib
```

The script should end with `Done. Next: replace ARCHIVER_HOST in /opt/epics/extensions/archappl/conf/appliances.xml`. The first `ls` should list `engine/webapps/engine`, `etl/webapps/etl`, `mgmt/webapps/mgmt` and `retrieval/webapps/retrieval`. The second should list `appliances.xml`, `log4j2.xml`, `logging.properties` and `policies.py` in `conf`, and one file in `mgmt/lib`, `mariadb-java-client-` followed by a version number and `.jar`. The `temp` and `work` links point at nothing until the services first start.

Open `conf/appliances.xml` in a text editor. In `data_retrieval_url`, replace `ARCHIVER_HOST` with this host’s full name, as `hostname -f` prints it. If other hosts on the LAN cannot reach this host by that name, use its IP address instead.

### Step 4: Create the configuration database

The script `bootstrap-mariadb.sh`, in the same folder `archiver-appliance`, creates the archiver’s configuration database. Comments at the top of the script explain each part. It:

- creates the MariaDB database `archappl` and the user `archappl`, who can use only that database. On Ubuntu, MariaDB’s `root` account logs in through `sudo`, with no password, so the script asks for `sudo`.
- creates the archiver’s tables with the script in the mgmt web app.
- puts the password into `mgmt/conf/context.xml`, copied in Step 3, in place of `ARCHAPPL_DB_PASSWORD`.
- lets only engineers and `epics` read `context.xml`, which now holds the password, through an access control list.

It stops without changing anything if the database or the user already exists, or if `context.xml` already holds a password.

Make a random password for the database user `archappl` in an environment variable, then run the script:

```text
export DB_PASSWORD=$(openssl rand -hex 16)
cd ~/epics4nasa/archiver-appliance
./bootstrap-mariadb.sh
```

The script should list four tables, `ArchivePVRequests`, `ExternalDataServers`, `PVAliases` and `PVTypeInfo`, and end with `Done.` The password is not needed again: if it is lost, set a new one in MariaDB and in `context.xml`.

### Step 5: Install and start the services

Install the systemd files from the folder [archiver-appliance](https://github.com/Observatory-Sciences/epics4nasa/tree/main/archiver-appliance) of the epics4nasa repository in `/etc/systemd/system`: the template unit `archappl@.service`, the target `archappl.target`, and the drop-in folders `archappl@engine.service.d`, `archappl@etl.service.d` and `archappl@retrieval.service.d`. The comments in the files explain each setting; Configuration and Service deployment summarise them. The folder belongs to `root`, so copy the files with `sudo`, from the folder `archiver-appliance` of a copy of the epics4nasa repository:

```text
cd ~/epics4nasa/archiver-appliance
sudo cp -r archappl@.service archappl@*.service.d archappl.target /etc/systemd/system/
ls /etc/systemd/system | grep archappl
```

`ls` should list `archappl.target`, `archappl@.service` and the three folders ending in `.service.d`.

Check the unit files for mistakes, then load them, enable the archiver at boot and start it:

```text
systemd-analyze verify /etc/systemd/system/archappl@.service /etc/systemd/system/archappl.target
sudo systemctl daemon-reload
sudo systemctl enable --now archappl.target
systemctl list-units 'archappl*'
```

`systemd-analyze` should print nothing. `systemctl list-units` should show `archappl.target` and the four services `archappl@engine`, `archappl@etl`, `archappl@mgmt` and `archappl@retrieval`, all `active`.

If a service still shows `activating`, or `inactive` with a `start` job, run `systemctl list-units 'archappl*'` again after a few seconds: systemd starts mgmt first, then the other three.

### Step 6: Check that the archiver is running

Follow the log while the archiver starts:

```text
journalctl -u 'archappl@*' -f
```

After about 40 seconds the log should show, from the `mgmt` web app:

```text
All components in this appliance have started up. We should be ready to start accepting UI requests
```

The log should contain no `ERROR` or `SEVERE` lines. Some warnings at start-up are expected and harmless:

- `Failed to scan [file:/usr/share/java/eclipse-jdt-core-compiler-batch.jar]`, with a Java stack trace, twice for each web app: Ubuntu’s Tomcat looks for a file that its packages do not install. Tomcat does not need it to run the archiver.
- `Hazelcast is starting in a Java modular environment ... without proper access to required Java packages`, and four lines starting `WARNING: A terminally deprecated method in sun.misc.Unsafe`: Hazelcast, which the web apps use to talk to each other, runs a little slower without these settings. Here it only connects the four web apps on this host.
- `TCP sender from /127.0.0.1:5075 ... exits because of error`, with `Socket is closed`: the archiver’s own PV Access server closing a connection while it starts.

Stop following the log with Ctrl+C, then ask the archiver about itself:

```text
curl -s http://localhost:17665/mgmt/bpl/getApplianceInfo
ls -l /var/lib/archappl /var/cache/archappl
```

`curl` should print one line of JSON with `"identity":"appliance0"`, the five URLs and the cluster port from `appliances.xml` and `"version"`. `ls` should show `sts`, `mts` and `lts`, and a folder for each web app, `engine`, `etl`, `mgmt` and `retrieval`, all owned by `epics`.

Open the archiver’s home page in a web browser on the host:

```text
http://localhost:17665/mgmt/ui/index.html
```

From another host on the LAN, use this host’s name in place of `localhost`. The page should show a text area for PV names, one per line, and buttons such as Archive and Check Status. Finally, restart the host, or run `sudo systemctl restart archappl.target`, and check that the archiver comes back by itself.

## Appendix B: Verification with the demo IOC

These checks archive the five PVs of the OPC UA demo IOC, plot their history in Phoebus, and check that archiving survives a restart. They need the archiver running (Appendix A) and the demo IOC running with its OPC UA server simulation or PLC, as in the OPC UA Demo IOC tutorial. Run them as an engineer on the archiver host.

| PV | Updates | What the archive should show |
| --- | --- | --- |
| `DEMO:Temperature` | Up to twice a second while it changes | Rises towards the setpoint with the heater on, falls back with it off |
| `DEMO:Setpoint` | When written | The values written in Step 4 |
| `DEMO:HeaterOn` | When written | `Off` and `On` |
| `DEMO:Status` | When the state changes | `Off`, `Heating`, `At setpoint` |
| `DEMO:Heartbeat` | Once a second | A count that goes up by one each second |

### Step 1: Check that the archiver host sees the demo PVs

```text
caget -a DEMO:Temperature DEMO:Setpoint DEMO:HeaterOn DEMO:Status DEMO:Heartbeat
```

Each line should show a value and no `INVALID`. Repeat the command after a few seconds: `DEMO:Heartbeat` should have gone up. If `caget` cannot connect, the archiver cannot either: fix the IOC or the network first.

### Step 2: Archive the demo PVs

Ask the archiver to archive the five PVs, through its management interface:

```text
curl -s "http://localhost:17665/mgmt/bpl/archivePV?pv=DEMO:Temperature,DEMO:Setpoint,DEMO:HeaterOn,DEMO:Status,DEMO:Heartbeat&samplingperiod=0.5"
```

The reply should be a JSON list with one entry per PV: its “pvName” and `"status":"Archive request submitted"`.

`samplingperiod=0.5` asks for a sampling period of half a second instead of the default 1 second, because `DEMO:Temperature` can change twice a second. In `MONITOR` mode the archiver keeps a buffer that holds about 10 seconds of samples at the sampling period; if the PV updates faster, the full buffer drops its oldest samples, so each write keeps only the newest ones and leaves a gap before them ([SCAN vs MONITOR](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/scan-vs-monitor.html)).

The same can be done on the archiver’s home page, `http://localhost:17665/mgmt/ui/index.html`: enter the PV names one per line, click Archive (specify sampling period) and enter 0.5.

### Step 3: Wait until the PVs are archived

For a few minutes after the request (the archiver documentation says up to about 5), the archiver measures each PV’s update rate and size before it starts archiving. Check the status:

```text
curl -s "http://localhost:17665/mgmt/bpl/getPVStatus?pv=DEMO:Temperature,DEMO:Setpoint,DEMO:HeaterOn,DEMO:Status,DEMO:Heartbeat" | jq
```

At first each PV shows `"status": "Initial sampling"`. Repeat the command until all five show `"status": "Being archived"`, with `"connectionState": "true"` and a recent `"lastEvent"`. On the home page, enter `DEMO:*` and click Check Status for the same table. A pattern such as DEMO:\* only finds PVs that are already being archived, so list the names while they are still in Initial sampling.

### Step 4: Make the demo process change

Turn the heater on with a setpoint of 40 degC, wait a few minutes, then turn it off:

```text
caput DEMO:Setpoint 40
caput DEMO:HeaterOn 1
```

```text
caput DEMO:HeaterOn 0
```

### Step 5: Look at the stored files

The engine writes its buffers to the short-term store about every 10 seconds:

```text
ls -lR /var/lib/archappl/sts | head -20
```

There should be a folder `DEMO` with one file per PV and hour, such as `Temperature:2026_12_18_14.pb`, owned by `epics` and growing. The hour in the name is in UTC. An hour or so later, the hour’s files move to `/var/lib/archappl/mts`.

### Step 6: Check that archiving survives a restart

```text
sudo systemctl restart archappl.target
journalctl -u 'archappl@*' -f
```

The log should show engine, etl and retrieval stopping first and mgmt last, all within about a second, then the four starting again. On the stop, mgmt logs one or more harmless `SEVERE` lines, `The web application [mgmt] created a ThreadLocal ...`: Tomcat checking for memory leaks as it unloads the web app.

Wait for `All components in this appliance have started up`, stop following the log with Ctrl+C, and check the status again as in Step 3. All five PVs should be `Being archived` again at once, with no new `Initial sampling`: the archiver read their settings back from MariaDB. Plotted in Phoebus (Step 7), `DEMO:Heartbeat` should show the samples up to the moment of the restart, then a gap of about the 40 seconds the archiver took to start. On the stop, the engine wrote the samples it still held, and ETL moved the short-term store into the medium-term store: `ls /var/lib/archappl/mts` now shows a folder `DEMO`.

### Step 7: Plot the history in Phoebus

The Phoebus Data Browser reads archived data from the retrieval web app with the `pbraw` protocol, the archiver’s `data_retrieval_url` with `http` replaced by `pbraw` ([CS-Studio](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/cstudio.html)). Phoebus’s site settings file, installed from the epics4nasa repository in the Phoebus Installation and First Screen tutorial (Appendix A, Step 3), already holds the archiver’s address and a workaround for a fault in this archiver release. Check that the installed file has them:

```text
grep -v '^#' /opt/epics/extensions/phoebus/settings.ini | grep -i archive
```

The output should be these three lines:

```text
org.csstudio.trends.databrowser3/urls=pbraw://localhost:17668/retrieval|Archiver
org.csstudio.trends.databrowser3/archives=pbraw://localhost:17668/retrieval|Archiver
org.phoebus.archive.reader.appliance/ppOptimizedWithLastSample=false
```

`urls` lists the archives offered when searching for PVs; `archives` are the ones a newly added PV reads from. On a host other than the archiver host, `localhost` should be the archiver host’s name.

The third line works around a fault in archiver 2.5.0: for plots shorter than 1.6 hours, such as the Data Browser’s default hour, the retrieval web app fails with `/ by zero` ([issue #566](https://github.com/archiver-appliance/epicsarchiverap/issues/566)), and Phoebus logs errors before it falls back to a slower way of reading the data. Remove the line once an archiver release includes the fix.

If a line is missing, install the file again as in the Phoebus tutorial. Restart Phoebus, then:

1. Open the menu Applications, Display, Data Browser.
2. Right-click the plot, choose Add PV and enter `DEMO:Temperature`.
3. Check that the time axis shows the last hour, the Data Browser’s default; zoom out if the heater was switched on earlier.

The plot should show the temperature from before Phoebus was started, read from the archive, joined to the live values.

While you type the PV name, the Phoebus log shows warnings from `ChannelFinderClientImpl` with a `java.net.ConnectException`. Phoebus looks PV names up in a ChannelFinder service, which this site does not run. The warnings are harmless (Phoebus Installation and First Screen).

## Sources

Archiver Appliance 2.5.0, from the release and the documentation at the `2.5.0` tag:

- [Release 2.5.0](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0): release notes, Java 25 requirement, release file and checksum
- [Quickstart](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/tutorials/quickstart.html) and [Install Guide](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/tutorials/installguide.html): ports 17665 to 17668, one Tomcat per web app
- [Architecture](https://epicsarchiver.readthedocs.io/en/2.5.0/maintainer/architecture.html): one Tomcat per web app for production systems
- [System requirements](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/system-requirements.html), [Environment variables](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/env-vars.html), [Configuration](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/configuration.html)
- [Setting up Tomcat](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/tomcat-setup.html), [Installing MySQL](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/mysql-setup.html), [Deploying the archiver appliance](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/deployment.html): stop engine, retrieval and etl before mgmt, start mgmt first
- [Storage](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/storage.html), [Policies](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/policies.html), [SCAN vs MONITOR](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/scan-vs-monitor.html)
- [Submit a PV for archiving](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/tutorials/submit-pv.html), [Fetch data](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/fetch-data.html), [CS-Studio](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/cstudio.html)
- The archiver source at the `2.5.0` tag: `build.gradle.kts` (Java 25 toolchain, release contents), `DefaultConfigService.java` (only mgmt opens the database; mgmt is the Hazelcast cluster member, the other web apps its clients), `Dockerfile` and `docker/` (MariaDB), the default `policies.py` and `archappl.properties`

Other software:

- [Apache Tomcat 10.1 documentation](https://tomcat.apache.org/tomcat-10.1-doc/): `CATALINA_HOME` and `CATALINA_BASE`, Host attributes; [Which Tomcat version](https://tomcat.apache.org/whichversion.html): Servlet API versions of Tomcat 10.1 and 11
- [Ubuntu package tomcat10-common](https://packages.ubuntu.com/noble/tomcat10-common): file lists of `tomcat10-common` and `tomcat10-user` 10.1.63, read from the packages
- [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html): `StateDirectory` and `CacheDirectory`; [systemd.unit](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html): template units, drop-in files, `PartOf`, `Requires`, `After`; [systemd.target](https://www.freedesktop.org/software/systemd/man/latest/systemd.target.html): `DefaultDependencies`
- [Phoebus Data Browser](https://control-system-studio.readthedocs.io/en/latest/app/databrowser/doc/index.html)
- Ubuntu 24.04 package versions (`openjdk-25-jdk-headless` 25.0.5, `tomcat10-common` 10.1.63, `mariadb-server` 10.11) checked with `apt-cache policy` on the Ubuntu 24.04 test workstation, 18 December 2026

Related OSL reports: EPICS Host Configuration Design, OPC UA Demo IOC, Phoebus Installation and First Screen.
