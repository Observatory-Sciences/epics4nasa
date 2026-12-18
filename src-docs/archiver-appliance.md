# EPICS Archiver Appliance: Installation, Configuration and Verification

Dec 18, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 18 December 2026 | DRAFT state, still testing. Do not run instructions yet!<br>Initial draft for discussion. Commands not yet tested |

## Introduction

The EPICS Archiver Appliance records the values of selected PVs over time and serves that history to clients such as the Phoebus Data Browser. This report installs release 2.5.0 on one Ubuntu 24.04 host, runs it as a systemd service under the `epics` account, and checks that it archives the PVs of the OPC UA demo IOC.

- Purpose: a repeatable archiver installation that the facility’s engineers can rebuild, upgrade and operate.
- Prerequisites: a host prepared with the EPICS Host Configuration Design, Appendix A, which creates the `epics` service account (UID 2001, no login shell, no home directory), `/opt/epics` and `/etc/profile.d/epics.sh`. For the checks in Appendix B, the demo IOC from the OPC UA Demo IOC tutorial must be running with its OPC UA server simulation or PLC, on this host or on the same LAN. This report does not repeat how to build and run it.
- Reader: an engineer (a member of the `engineers` group). Steps that change the operating system use `sudo`.

The archiver is developed by the EPICS community on GitHub ([archiver-appliance/epicsarchiverap](https://github.com/archiver-appliance/epicsarchiverap)); the documentation for this release is at [epicsarchiver.readthedocs.io/en/2.5.0](https://epicsarchiver.readthedocs.io/en/2.5.0/).

In scope:

- One archiver appliance on one host: Java, Tomcat, the MariaDB configuration database, the four archiver web apps and their configuration.
- The systemd unit that starts the archiver at boot as `epics`, and the commands to operate it.
- Adding PVs to the archive and reading their history back, with the web pages, `curl` and Phoebus.

Out of scope:

- A cluster of several appliances, a failover pair, and load-balanced retrieval.
- Tuning for thousands of PVs, a separate data disk and backups of the archived data (to agree once the PV count and retention time are known).
- Building the archiver from source.

## What gets installed

Archiver Appliance 2.5.0 runs in one Apache Tomcat 10.1 server on Java 25, with its PV configuration in a local MariaDB database. Java, Tomcat and MariaDB are Ubuntu packages that apt keeps up to date; only the archiver itself comes from a release archive. Nothing is built from source.

| Component | Version | Location | Source |
| --- | --- | --- | --- |
| Archiver Appliance | 2.5.0 (released 5 October 2026) | `/opt/epics/extensions/archappl` | `archappl_v2.5.0.tar.gz`, about 774 MB, from the [2.5.0 release on GitHub](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0) |
| Apache Tomcat | 10.1 | `/usr/share/tomcat10` | OS packages `tomcat10-common` (the program) and `tomcat10-user` (default configuration files) |
| Java Development Kit | 25 | `/usr/lib/jvm/java-25-openjdk-amd64` | OS package `openjdk-25-jdk-headless` |
| MariaDB server | 10.11 | OS service `mariadb`, data in `/var/lib/mysql` | OS package `mariadb-server` |
| systemd unit |  | `/etc/systemd/system/archappl.service` | `archiver-appliance/archappl.service` in the epics4nasa repository |
| Archived data |  | `/var/lib/archappl/sts`, `mts` and `lts` | Created by systemd at service start, owned by `epics` |
| Tomcat scratch space |  | `/var/cache/archappl/temp` and `work` | Created by systemd at service start, owned by `epics` |

Version choices:

- Java 25: release 2.5.0 makes Java 25 the lowest supported version ([release notes](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0)), and it needs the JDK, not only the runtime ([System requirements](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/system-requirements.html)). Ubuntu 24.04 ships OpenJDK 25 in its updates. The host’s default `java` stays at 21 for Phoebus; the archiver finds Java 25 through `JAVA_HOME` in its unit file.
- Tomcat 10.1: the archiver documentation asks for Tomcat 11.0.12 or later, but Ubuntu 24.04 packages only Tomcat 10.1. Tomcat 10.1 has the same Jakarta Servlet API as Tomcat 11, apart from a few additions in 11 ([Which version](https://tomcat.apache.org/whichversion.html)). The 2.5.0 source uses none of those additions and no Tomcat classes of its own, so the archiver runs on Tomcat 10.1, and Tomcat stays an Ubuntu package that apt keeps up to date. The archiver project does not test this combination itself; Keeping it up to date says what to do if a later release needs Tomcat 11.
- Only the Tomcat program and its default configuration files are installed, not Ubuntu’s package `tomcat10`. That package adds a separate Tomcat service on port 8080 under its own `tomcat` account, which the archiver does not use.
- MariaDB: the archiver keeps each PV’s archiving settings in a MySQL-compatible database by default ([MySQL setup](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/mysql-setup.html)). MariaDB is Ubuntu’s packaged MySQL-compatible server and is what the archiver’s own Docker images use. The release already contains the MariaDB JDBC driver.

The archiver directory is a Tomcat instance directory (`CATALINA_BASE`) that holds only the archiver’s code and configuration:

```text
/usr/share/tomcat10/         Tomcat 10.1 from Ubuntu's packages (CATALINA_HOME)

/opt/epics/extensions/
└── archappl/                the archiver's Tomcat instance (CATALINA_BASE)
    ├── conf/                Tomcat configuration: server.xml, context.xml, ...
    │   └── archappl/        archiver configuration: appliances.xml, policies.py
    ├── lib/                 log4j2.xml and the MariaDB JDBC driver
    ├── webapps/             the four web apps, unpacked: mgmt, engine, etl, retrieval
    ├── temp -> /var/cache/archappl/temp
    └── work -> /var/cache/archappl/work
```

Layout and working practice:

- The archiver is an extension, so it follows the host configuration design: engineers install and change it as themselves, without `sudo`, and the `epics` account can only read it.
- `epics` writes only to `/var/lib/archappl` (archived data) and `/var/cache/archappl` (Tomcat scratch space). systemd creates both, owned by `epics`, each time the service starts.
- `conf/context.xml` holds the database password, so only engineers and `epics` can read it.
- The archiver’s documentation runs each of its four web apps in its own Tomcat for large installations. One appliance at this facility runs all four in one Tomcat, as the archiver’s quick start and its single-container Docker image do: one process, one port, one unit and one log. The stored data does not depend on this choice.

## How it works

The archiver is four Java web apps that run together in one Tomcat server, started by systemd as the `epics` account. The engine collects samples from the IOCs, the ETL moves them through three stores on local disk, and clients read the history back through the retrieval app.

![The archiver is one service: the mgmt, retrieval, etl and engine web apps run in one Tomcat as service archappl, user epics. MariaDB holds the PV settings, engineers add PVs from a browser or curl, Phoebus reads history through retrieval, the engine monitors the demo IOC over Channel Access, and samples move from STS to MTS to LTS under /var/lib/archappl](images/archiver-architecture.png)

Engineers add PVs through the mgmt web pages or its API; mgmt keeps each PV’s settings in MariaDB, so they survive a restart. The engine connects to each archived PV over Channel Access (or PV Access, for names that start with `pva://`) and writes its samples to the short-term store. ETL then moves older data to the medium-term and long-term stores, and retrieval reads all three to answer clients such as the Phoebus Data Browser ([Architecture](https://github.com/archiver-appliance/epicsarchiverap/blob/2.5.0/ARCHITECTURE.md)).

## Configuration

The archiver takes its settings from environment variables in its systemd unit, two archiver files in `conf/archappl`, and Tomcat’s own files in `conf` and `lib`. Each PV’s archiving settings are then stored in MariaDB when the PV is added.

Environment variables, set in `archappl.service` ([Environment variables](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/env-vars.html)):

| Variable | Value | Purpose |
| --- | --- | --- |
| `ARCHAPPL_APPLIANCES` | `/opt/epics/extensions/archappl/conf/archappl/appliances.xml` | The appliances in the cluster: here one |
| `ARCHAPPL_MYIDENTITY` | `appliance0` | Which entry in `appliances.xml` is this host |
| `ARCHAPPL_POLICIES` | `/opt/epics/extensions/archappl/conf/archappl/policies.py` | The policy script that decides how a new PV is archived |
| `ARCHAPPL_SHORT_TERM_FOLDER` | `/var/lib/archappl/sts` | Short-term store (STS) |
| `ARCHAPPL_MEDIUM_TERM_FOLDER` | `/var/lib/archappl/mts` | Medium-term store (MTS) |
| `ARCHAPPL_LONG_TERM_FOLDER` | `/var/lib/archappl/lts` | Long-term store (LTS) |
| `ARCHAPPL_ALL_APPS_ON_ONE_JVM` | `true` | Tells the archiver that its four web apps share one Java process, so it starts fewer internal threads |
| `EPICS_CA_AUTO_ADDR_LIST`, `EPICS_PVA_AUTO_ADDR_LIST` | `YES` | Search for PVs by broadcast, as in `/etc/profile.d/epics.sh`, which services do not read. `EPICS_CA_ADDR_LIST` stays unset |
| `JAVA_HOME` | `/usr/lib/jvm/java-25-openjdk-amd64` | The Java that runs Tomcat |
| `CATALINA_HOME`, `CATALINA_BASE` | `/usr/share/tomcat10`, `/opt/epics/extensions/archappl` | Tomcat’s program and the archiver’s instance directory |
| `JAVA_OPTS` | `-XX:+UseG1GC -Xms1G -Xmx2G -XX:+ExitOnOutOfMemoryError -ea` | Java memory: starts with 1 GB, grows to at most 2 GB. Raise `-Xmx` if many PVs are archived. If Java runs out of memory it exits, and systemd restarts it |

Files:

| File | Contents |
| --- | --- |
| `conf/archappl/appliances.xml` | One appliance, `appliance0`, with the URLs of its four web apps, all on port 17665. `data_retrieval_url` uses the host’s name, because clients on other hosts and web browsers use it to fetch data |
| `conf/archappl/policies.py` | A copy of the policy script shipped in the release, unchanged (see Storage and policies) |
| `conf/server.xml` | Tomcat’s single HTTP port, 17665, and the web app directory. The shutdown port is disabled because systemd stops Tomcat |
| `conf/context.xml` | The connection pool `jdbc/archappl` to the MariaDB database `archappl`, with its user and password. The archiver requires this pool name |
| `conf/logging.properties` | Tomcat’s own messages go to the console, which systemd sends to journald |
| `lib/log4j2.xml` | The archiver’s log levels: errors, plus start-up and configuration messages. The unit points the archiver at this file with the Java option -Dlog4j2.configurationFile; without it, each web app uses its own built-in settings |

The archiver’s web pages and its `/mgmt/bpl` management interface have no login. Anyone who can reach port 17665 can add, pause and delete PVs, so the port must only be reachable from the isolated EPICS LAN. The archiver also listens on every network interface on port 16670, where its web apps talk to each other, and on port 5075, its own PV Access server; keep these off other networks too.

### Storage and policies

The archiver writes each PV’s samples into three stores, and its ETL process (extract, transform, load) moves data from one to the next as it ages ([Storage](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/storage.html)). The stores and file sizes below come from the default `policies.py`:

| Store | Folder | One file per PV holds | Data moves on |
| --- | --- | --- | --- |
| STS | `/var/lib/archappl/sts` | One hour | To the MTS once the hour is over |
| MTS | `/var/lib/archappl/mts` | One day | To the LTS, a day at a time, once it holds more than two days |
| LTS | `/var/lib/archappl/lts` | One year | Kept: nothing deletes it |

The files are organised by PV name: the data of `DEMO:Temperature` for 2026 is in `/var/lib/archappl/lts/DEMO/Temperature:2026.pb`. The LTS grows for as long as PVs are archived, so its disk use must be watched until a retention time is agreed.

Large installations put the STS on a RAM disk to save disk writes. Here all three stores are on disk, so a power cut loses at most the samples the archiver had not yet written, not the last hour. On a normal stop the archiver also moves the STS into the MTS before it exits.

When a PV is added, the archiver watches it for a few minutes to measure its update rate, then runs `policies.py` to choose how to archive it ([Policies](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/policies.html)). The default policy archives every PV in `MONITOR` mode with a sampling period of 1 second, through all three stores, and for `ai`, `ao`, `longin` and some other record types also archives the alarm and display limit fields, such as `HIHI` and `HOPR`. The choice is stored with the PV: a later change to `policies.py` applies only to PVs added after it.

## Service deployment

The archiver runs as the systemd service `archappl` under the `epics` account, as IOCs do in the host configuration design. systemd starts Tomcat at boot after MariaDB, restarts it if it fails, and journald keeps its output. The unit file is `archiver-appliance/archappl.service` in the epics4nasa repository, installed as `/etc/systemd/system/archappl.service` (Appendix A, Step 7).

| Unit setting | Value | Why |
| --- | --- | --- |
| `User`, `Group` | `epics` | The service account, which can read the archiver but not change it |
| `Wants`, `After` | `mariadb.service` | The archiver reads its PV configuration from MariaDB at start-up. Wants rather than Requires, so a MariaDB restart (such as a security update) does not also restart the archiver; its connection pool reconnects by itself |
| `Environment` | See Configuration | Services do not read `/etc/profile.d`, so every setting is in the unit |
| `StateDirectory` | `archappl`, `archappl/sts`, `archappl/mts`, `archappl/lts` | systemd creates `/var/lib/archappl` and the three store folders, owned by `epics` |
| `CacheDirectory` | `archappl`, `archappl/temp`, `archappl/work` | The same for Tomcat’s scratch space in `/var/cache/archappl` |
| `ExecStart` | `/usr/share/tomcat10/bin/catalina.sh run` | Runs Tomcat in the foreground, so systemd watches the Java process and journald gets its output |
| `SuccessExitStatus` | `143` | Java exits with 143 after a normal stop, which is not a failure |
| `TimeoutStopSec` | `180` | Time for the archiver to write its buffers and move the STS into the MTS before systemd kills it |
| `Restart`, `RestartSec` | `on-failure`, `30` | Restart after a crash, 30 seconds later |

The unit file also sets a few smaller things, each explained by a comment next to it: `NoNewPrivileges` (the archiver can never gain privileges), `WorkingDirectory` (the scratch space, as `epics` cannot write to `/`), `LogRateLimitIntervalSec=0` (journald keeps every line, even at debug level), `UMASK` (engineers can read the archived data), `CATALINA_OPTS` (use `lib/log4j2.xml`, and no usage reports from the Hazelcast library) and `ExecStartPre=/usr/bin/env` (the journal shows the environment the service started with). ProtectSystem, ProtectHome, PrivateTmp and PrivateDevices put the archiver in a sandbox: it can write only to /var/lib/archappl and /var/cache/archappl, and cannot see home directories, other services’ temporary files or hardware devices.

Everyday commands:

| Task | Command |
| --- | --- |
| Status, and the last log lines | `systemctl status archappl` |
| Follow the log | `journalctl -u archappl -f` |
| Log since the host started | `journalctl -u archappl -b` |
| Stop, start, restart | `sudo systemctl stop archappl`, `sudo systemctl start archappl`, `sudo systemctl restart archappl` |
| Start at boot, or not | `sudo systemctl enable archappl`, `sudo systemctl disable archappl` |
| After editing the unit file | `sudo systemctl daemon-reload`, then restart |

A start takes about half a minute: the service shows as active at once, but the archiver only answers requests once all four web apps are up and the log shows `All components in this appliance have started up`. Until then its management interface answers with HTTP error 500 and logs `We do not let the actions complete until all the components have started up`.

Changes to the archiver’s own files in `/opt/epics/extensions/archappl` (configuration, a new release) are made by engineers without `sudo`, followed by a restart. The archived data in `/var/lib/archappl` belongs to `epics`; engineers only read it. The unit sets UMASK=0022 for this: without it, Tomcat’s start script makes every file the archiver writes readable by epics alone.

## Keeping it up to date

apt keeps Java 25, Tomcat 10.1 and MariaDB up to date, and Ubuntu’s unattended upgrades install their security updates every day. Only the archiver comes from a release archive, so nothing updates it: engineers upgrade it by hand.

| Component | Updated by | What engineers do |
| --- | --- | --- |
| Java 25 (`openjdk-25-jdk-headless`) | apt, automatically for security updates | Restart `archappl` after a Java update, at a convenient time. The running archiver keeps using the old Java files until it restarts, which can cause odd failures. `/var/log/apt/history.log` shows what apt installed and when |
| Tomcat 10.1 (`tomcat10-common`, `libtomcat10-java`) | apt, automatically for security updates | Restart `archappl` after a Tomcat update, as after a Java update |
| MariaDB (`mariadb-server`) | apt, automatically for security updates | Nothing. The archiver keeps running while MariaDB restarts and reconnects to it afterwards |
| Default `java` (Java 21, for Phoebus) | Set by hand with `update-alternatives` (Appendix A, Step 1) | Nothing: the setting survives updates. After installing any other Java, check that `java -version` still prints 21 |
| Archiver Appliance | Nobody | Follow the [archiver’s releases on GitHub](https://github.com/archiver-appliance/epicsarchiverap/releases) and upgrade as in Upgrading. The libraries inside the archiver, such as its database driver, are only updated by a new archiver release |

Two limits to keep in mind:

- `openjdk-25-jdk-headless`, the Tomcat 10 packages and `mariadb-server` are in Ubuntu’s `universe` section. Their security updates come from the Ubuntu community, without the guaranteed support that Canonical gives packages in `main` (such as Java 21) or through Ubuntu Pro.
- A future archiver release may need a newer Java or Tomcat than Ubuntu 24.04 offers, as 2.5.0 moved to Java 25. Check the release notes against `apt-cache policy` before planning an upgrade. If a release needs Tomcat 11, unpack Tomcat 11 from [Apache’s release archive](https://archive.apache.org/dist/tomcat/tomcat-11/) under `/opt/epics/extensions` and point `CATALINA_HOME` and `ExecStart` in the unit file at it. The archiver’s instance directory stays as it is, but Tomcat 11 then gets no updates from apt: check the [Tomcat 11 security page](https://tomcat.apache.org/security-11.html) about once a month.

## Upgrading

An archiver upgrade replaces the four web apps and keeps the configuration, the database and the archived data. Read the new release’s notes first: a release can raise the Java or Tomcat version it needs, as 2.5.0 did, or change the database tables.

- Download and unpack the new release as in Appendix A, Step 2, into a new folder such as `~/downloads/archappl-<version>`.
- Stop the service: `sudo systemctl stop archappl`.
- In `/opt/epics/extensions/archappl`, move `webapps` aside as `webapps-<old version>`, then unpack the new web apps and copy the MariaDB driver as in Appendix A, Step 3.
- Compare the new release’s `policies.py` with `conf/archappl/policies.py` and take over any changes the release notes call for.
- Make the new files readable with chmod -R u+rwX,g+rwX,o+rX webapps lib (not the whole directory, which would make conf/context.xml and its password readable by everyone again), start the service, and check it as in Appendix A, Step 8.
- When the new release works, delete `webapps-<old version>`.

Java and Tomcat are upgraded by apt with the rest of the host (Keeping it up to date). Nothing in `archappl` changes; restart the service afterwards.

## Troubleshooting

Start with the log: `journalctl -u archappl -b`. The archiver logs errors and its start-up steps there.

| Symptom | Likely cause | Check |
| --- | --- | --- |
| The service stops at once, the log shows `UnsupportedClassVersionError` | Tomcat runs on a Java older than 25 | `JAVA_HOME` in the unit file, and that `/usr/lib/jvm/java-25-openjdk-amd64` exists |
| The log shows `NoSuchMethodError` or `ClassNotFoundException` for a `jakarta.` class | The archiver release uses a Tomcat 11 feature that Tomcat 10.1 lacks | The release notes. Install Tomcat 11 as in Keeping it up to date |
| The log shows errors about `jdbc/archappl`, or `Access denied for user 'archappl'` | MariaDB is not running, or the password in `conf/context.xml` is wrong | `systemctl status mariadb`, and log in with `mariadb --user=archappl -p archappl` |
| The log shows `ClassNotFoundException: org.mariadb.jdbc.Driver` | The driver is missing from `lib` | Appendix A, Step 3 |
| The log shows `Permission denied` | `epics` cannot read a file, or the `temp` and `work` links are missing | `sudo -u epics head -1 <file>`, and `ls -l /opt/epics/extensions/archappl` |
| The log shows `Address already in use` | Another program uses port 17665 or 16670, such as a quick-start archiver | `sudo ss -ltnp` and look for those ports |
| `curl` to port 17665 fails, or returns HTTP error 500, for about half a minute after a start | The archiver is still starting | Wait for `All components in this appliance have started up` in the log |
| A PV stays in `Initial sampling` | The archiver cannot connect to the PV | `caget` the PV on the archiver host. The archiver searches the same way, with the EPICS settings in its unit file |
| `getData` returns no samples | The time range is not in UTC, or the PV is not archived yet | Appendix B, Steps 3 and 5 |
| The disk fills up | The long-term store keeps all data | `du -sh /var/lib/archappl/*` |
| The log shows Read-only file system | The archiver tried to write outside /var/lib/archappl and /var/cache/archappl, which the unit’s sandbox (ProtectSystem=strict) does not allow | The path in the message. Report it before loosening the sandbox |
| An array PV (a waveform) never connects or stores no samples, while short PVs work | The array is larger than Channel Access accepts by default, 16384 bytes (about 2000 numbers) | Add Environment=EPICS\_CA\_MAX\_ARRAY\_BYTES=\<bytes> to the unit file, at least the IOC’s own value, then sudo systemctl daemon-reload and restart |

## Appendix A: Installation tutorial

Step by step, the commands that install the archiver on a host prepared with the EPICS Host Configuration Design, Appendix A. Run them in the order given, as an engineer (a member of the `engineers` group), in one terminal: Step 5 uses a shell variable set earlier in that step. Only Steps 1, 5 and 7 use `sudo`.

Steps 4 and 5 give the name and full content of each configuration file; Step 7 installs the systemd unit file straight from the repository. Create each file with a text editor, such as `nano`, or copy it from the epics4nasa repository, folder `archiver-appliance`, which holds the same files with the same names. Where a file contains a placeholder in capitals, such as `ARCHIVER_HOST`, the step says what to put in its place.

### Step 1: Install Java 25, Tomcat and MariaDB

```text
sudo apt update
sudo apt install openjdk-25-jdk-headless tomcat10-common tomcat10-user mariadb-server
```

`tomcat10-common` installs the Tomcat program in `/usr/share/tomcat10`, and `tomcat10-user` the default configuration files for a Tomcat instance in `/usr/share/tomcat10/skel`. Do not install the package `tomcat10`: it starts a second, separate Tomcat on port 8080.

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

### Step 2: Download the archiver

Download the release archive, about 774 MB, into `~/downloads/archappl-2.5.0`:

```text
mkdir -p ~/downloads/archappl-2.5.0
cd ~/downloads/archappl-2.5.0
curl -L -O https://github.com/archiver-appliance/epicsarchiverap/releases/download/2.5.0/archappl_v2.5.0.tar.gz
```

Check that the download is complete and unchanged. The SHA-256 checksum is the one GitHub shows for the release file:

```text
echo "32454b95bf7073ac385849c7f0f090ba04e9a1cf9d1c756dd150cb298b23ac76  archappl_v2.5.0.tar.gz" | sha256sum -c
```

The line should end in `OK`. Unpack the archive here; it unpacks into the current directory:

```text
tar -xzf archappl_v2.5.0.tar.gz
ls
```

`ls` should list, among others, `engine.war`, `etl.war`, `mgmt.war`, `retrieval.war`, `install_scripts`, `quickstart.sh` and `LICENSE`. Each `.war` file (web application archive) is one of the archiver’s four web apps.

### Step 3: Create the archiver’s Tomcat instance

Create the instance directory, `/opt/epics/extensions/archappl`, and start it with a copy of the default instance configuration from `tomcat10-user`:

```text
mkdir -p /opt/epics/extensions/archappl/{conf/archappl,lib,webapps}
cd /opt/epics/extensions/archappl
cp /usr/share/tomcat10/skel/conf/* conf/
```

Unpack the four web apps, each into its own directory under `webapps`, with the `jar` tool from Java 25:

```text
for app in mgmt engine etl retrieval; do
    mkdir webapps/$app
    (cd webapps/$app && /usr/lib/jvm/java-25-openjdk-amd64/bin/jar -xf ~/downloads/archappl-2.5.0/$app.war)
done
ls webapps
```

`ls` should list `engine`, `etl`, `mgmt` and `retrieval`.

Tomcat’s connection pool needs the MariaDB JDBC driver in the instance’s `lib` directory. Copy it from the `mgmt` web app, which contains it:

```text
cp webapps/mgmt/WEB-INF/lib/mariadb-java-client-*.jar lib/
ls lib
```

`ls` should show one file, `mariadb-java-client-` followed by a version number and `.jar`.

Tomcat writes temporary files to `temp` and `work` in the instance directory, which `epics` cannot write to. Point them at the scratch space that systemd creates for the service in `/var/cache/archappl`:

```text
ln -s /var/cache/archappl/temp temp
ln -s /var/cache/archappl/work work
```

The links point at nothing until the service first starts.

### Step 4: Write the configuration files

Still in `/opt/epics/extensions/archappl`. Start with a copy of the policy script shipped in the release:

```text
cp webapps/mgmt/WEB-INF/classes/policies.py conf/archappl/
```

Create `conf/archappl/appliances.xml` with this content (repository: `archiver-appliance/conf/archappl/appliances.xml`):

```text
<!--
  The appliances in this archiver cluster: one, appliance0, on this host.
  All four web apps run in one Tomcat on port 17665.
  Replace ARCHIVER_HOST with this host's name, as clients on the network
  reach it (hostname -f). data_retrieval_url is the address that clients such
  as the Phoebus Data Browser and the mgmt web pages use to fetch data.
-->
<appliances>
  <appliance>
    <identity>appliance0</identity>
    <cluster_inetport>localhost:16670</cluster_inetport>
    <mgmt_url>http://localhost:17665/mgmt/bpl</mgmt_url>
    <engine_url>http://localhost:17665/engine/bpl</engine_url>
    <etl_url>http://localhost:17665/etl/bpl</etl_url>
    <retrieval_url>http://localhost:17665/retrieval/bpl</retrieval_url>
    <data_retrieval_url>http://ARCHIVER_HOST:17665/retrieval</data_retrieval_url>
  </appliance>
</appliances>
```

In `data_retrieval_url`, replace `ARCHIVER_HOST` with this host’s full name, as `hostname -f` prints it. If other hosts on the LAN cannot reach this host by that name, use its IP address instead.

Replace the content of `conf/server.xml` with this, which gives Tomcat a single port, 17665 (repository: `archiver-appliance/conf/server.xml`):

```text
<?xml version="1.0" encoding="UTF-8"?>
<!--
  Tomcat server.xml for the EPICS Archiver Appliance.
  One HTTP port, 17665, serves all four web apps: mgmt, engine, etl, retrieval.
  The shutdown port is disabled (-1): systemd stops Tomcat with SIGTERM.
-->
<Server port="-1" shutdown="SHUTDOWN">
  <Listener className="org.apache.catalina.startup.VersionLoggerListener" />
  <Listener className="org.apache.catalina.core.JreMemoryLeakPreventionListener" />
  <Listener className="org.apache.catalina.mbeans.GlobalResourcesLifecycleListener" />
  <Listener className="org.apache.catalina.core.ThreadLocalLeakPreventionListener" />

  <Service name="Catalina">
    <Connector port="17665" protocol="HTTP/1.1" connectionTimeout="20000" />
    <Engine name="Catalina" defaultHost="localhost">
      <!-- The web apps are unpacked by hand into webapps/ and only change
           when an engineer deploys a new release, so Tomcat neither unpacks,
           watches nor creates anything in this read-only directory tree. -->
      <Host name="localhost" appBase="webapps"
            unpackWARs="false" autoDeploy="false" createDirs="false" />
    </Engine>
  </Service>
</Server>
```

Replace the content of `conf/logging.properties` with this, which sends Tomcat’s own messages to the console only; systemd passes them to journald (repository: `archiver-appliance/conf/logging.properties`):

```text
# Tomcat's own log messages go to the console only. Under systemd the console
# is journald: read the messages with  journalctl -u archappl
handlers = java.util.logging.ConsoleHandler
.handlers = java.util.logging.ConsoleHandler
.level = INFO

java.util.logging.ConsoleHandler.level = INFO
java.util.logging.ConsoleHandler.formatter = org.apache.juli.OneLineFormatter
java.util.logging.ConsoleHandler.encoding = UTF-8
```

Create `lib/log4j2.xml` with this content, which sets the archiver’s own log levels (repository: `archiver-appliance/lib/log4j2.xml`):

```text
<!--
  Log levels for the EPICS Archiver Appliance. Messages go to the console,
  which is journald under systemd. Errors from everything, plus the archiver's
  configuration and start-up messages (loggers named config.*) at INFO.
  For more detail while debugging, change the Root level to "info" or "debug"
  and restart the service.
-->
<Configuration>
  <Appenders>
    <Console name="STDOUT" target="SYSTEM_OUT">
      <PatternLayout pattern="%-5p [%t] %c{2} - %m%n"/>
    </Console>
  </Appenders>
  <Loggers>
    <Logger name="config" level="info"/>
    <Root level="error">
      <AppenderRef ref="STDOUT"/>
    </Root>
  </Loggers>
</Configuration>
```

Let other engineers change every file, and `epics` read them:

```text
cd /opt/epics/extensions
chmod -R u+rwX,g+rwX,o+rX archappl
```

### Step 5: Create the configuration database

Make a random password for the database user `archappl` and keep it in a shell variable for the rest of this step:

```text
DB_PASSWORD=$(openssl rand -hex 16)
```

Create the database and its user. On Ubuntu, MariaDB’s `root` account logs in through `sudo`, with no password:

```text
sudo mariadb -e "CREATE DATABASE archappl;
    CREATE USER 'archappl'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
    GRANT ALL PRIVILEGES ON archappl.* TO 'archappl'@'localhost';"
```

Create the archiver’s tables with the script in the `mgmt` web app, and list them:

```text
cd /opt/epics/extensions/archappl
mariadb --user=archappl --password="$DB_PASSWORD" archappl < webapps/mgmt/install/archappl_mysql.sql
mariadb --user=archappl --password="$DB_PASSWORD" archappl -e "SHOW TABLES"
```

The list should show four tables: `ArchivePVRequests`, `ExternalDataServers`, `PVAliases` and `PVTypeInfo`.

Replace the content of `conf/context.xml` with this, which defines the connection pool (repository: `archiver-appliance/conf/context.xml`):

```text
<?xml version="1.0" encoding="UTF-8"?>
<!--
  Tomcat context.xml for the EPICS Archiver Appliance, read by every web app.
  jdbc/archappl is the connection pool to the MariaDB database that holds the
  archiver's PV configuration. The name jdbc/archappl is fixed by the archiver.
  Replace ARCHAPPL_DB_PASSWORD with the password of the MariaDB user archappl.
  validationInterval="0" checks each connection before use, so the first
  database call after a MariaDB restart does not fail on a closed connection.
-->
<Context>
  <WatchedResource>WEB-INF/web.xml</WatchedResource>
  <WatchedResource>${catalina.base}/conf/web.xml</WatchedResource>

  <Resource name="jdbc/archappl"
            auth="Container"
            type="javax.sql.DataSource"
            factory="org.apache.tomcat.jdbc.pool.DataSourceFactory"
            driverClassName="org.mariadb.jdbc.Driver"
            url="jdbc:mariadb://localhost:3306/archappl"
            username="archappl"
            password="ARCHAPPL_DB_PASSWORD"
            testWhileIdle="true"
            testOnBorrow="true"
            testOnReturn="false"
            validationQuery="SELECT 1"
            validationInterval="0"
            timeBetweenEvictionRunsMillis="30000"
            maxActive="10"
            maxIdle="10"
            minIdle="2"
            maxWait="10000"
            initialSize="2"
            removeAbandonedTimeout="60"
            removeAbandoned="true"
            logAbandoned="true"
            minEvictableIdleTimeMillis="30000"
            jmxEnabled="true" />
</Context>
```

In `password`, replace `ARCHAPPL_DB_PASSWORD` with the password made at the start of this step, which `echo $DB_PASSWORD` prints.

The file now holds the password, so only engineers and `epics` may read it. Give `epics` read access through an access control list and take away access for everyone else:

```text
setfacl -m g:epics:r conf/context.xml
chmod 660 conf/context.xml
getfacl conf/context.xml
```

The `getfacl` output should include `group:epics:r--` and `other::---`. Check that `epics` can read the file and the rest of the installation:

```text
sudo -u epics head -1 /opt/epics/extensions/archappl/conf/context.xml
sudo -u epics ls /opt/epics/extensions/archappl/webapps/mgmt/ui/index.html
```

Both commands should print a line and no `Permission denied`. The password is not needed again: if it is lost, set a new one in MariaDB and in `context.xml`.

### Step 6: Check the installation as epics

Before installing the service, check that Java 25 and Tomcat run as `epics`:

```text
sudo -u epics env JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64 \
    CATALINA_BASE=/opt/epics/extensions/archappl \
    /usr/share/tomcat10/bin/version.sh
```

The output should show `Server version:` with `Apache Tomcat/10.1.` and `JVM Version:` starting with `25.0.`, and no `Permission denied`. The four `WARNING` lines about a restricted method are the same harmless Java 25 notices as in Step 1.

### Step 7: Install and start the service

Install the unit file [`archiver-appliance/archappl.service`](https://github.com/Observatory-Sciences/epics4nasa/blob/main/archiver-appliance/archappl.service) from the epics4nasa repository as `/etc/systemd/system/archappl.service`. The comments in the file explain each setting; Configuration and Service deployment summarise them. The folder belongs to `root`, so copy the file with `sudo`, from the top folder of a copy of the epics4nasa repository:

```text
sudo cp archiver-appliance/archappl.service /etc/systemd/system/
```

Check it for mistakes, then load it, enable it at boot and start it:

```text
systemd-analyze verify /etc/systemd/system/archappl.service
sudo systemctl daemon-reload
sudo systemctl enable --now archappl
```

`systemd-analyze` should print no errors.

### Step 8: Check that the archiver is running

Follow the log while the archiver starts:

```text
journalctl -u archappl -f
```

After about half a minute the log should show, from the `mgmt` web app:

```text
All components in this appliance have started up. We should be ready to start accepting UI requests
```

The log should contain no `ERROR` or `SEVERE` lines. Some warnings at start-up are expected and harmless:

- `Failed to scan [file:/usr/share/java/eclipse-jdt-core-compiler-batch.jar]`, with a Java stack trace, twice for each web app: Ubuntu’s Tomcat looks for a file that its packages do not install. Tomcat does not need it to run the archiver.
- `Hazelcast is starting in a Java modular environment ... without proper access to required Java packages`, and four lines starting `WARNING: A terminally deprecated method in sun.misc.Unsafe`: Hazelcast, which the web apps use to talk to each other, runs a little slower without these settings. It is only used inside this one Java process.
- `TCP sender from /127.0.0.1:5075 ... exits because of error`, with `Socket is closed`: the archiver’s own PV Access server closing a connection while it starts.

Stop following the log with Ctrl+C, then ask the archiver about itself:

```text
curl -s http://localhost:17665/mgmt/bpl/getApplianceInfo
ls -l /var/lib/archappl /var/cache/archappl
```

`curl` should print one line of JSON with `"identity":"appliance0"`, the five URLs and the cluster port from `appliances.xml` and `"version"`. `ls` should show `sts`, `mts` and `lts`, and `temp` and `work`, all owned by `epics`.

Open the archiver’s home page in a web browser on the host:

```text
http://localhost:17665/mgmt/ui/index.html
```

From another host on the LAN, use this host’s name in place of `localhost`. The page should show a text area for PV names, one per line, and buttons such as Archive and Check Status. Finally, restart the host, or run `sudo systemctl restart archappl`, and check that the archiver comes back by itself.

## Appendix B: Verification with the demo IOC

These checks archive the five PVs of the OPC UA demo IOC, read their history back three ways, and check that archiving survives a restart. They need the archiver running (Appendix A) and the demo IOC running with its OPC UA server simulation or PLC, as in the OPC UA Demo IOC tutorial. Run them as an engineer on the archiver host.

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

The same can be done on the archiver’s home page: enter the PV names one per line, click Archive (specify sampling period) and enter 0.5.

### Step 3: Wait until the PVs are archived

For a few minutes after the request (the archiver documentation says up to about 5), the archiver measures each PV’s update rate and size before it starts archiving. Check the status:

```text
curl -s "http://localhost:17665/mgmt/bpl/getPVStatus?pv=DEMO:Temperature,DEMO:Setpoint,DEMO:HeaterOn,DEMO:Status,DEMO:Heartbeat" | python3 -m json.tool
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

### Step 5: Read the history back

Ask the retrieval web app for the last 10 minutes of `DEMO:Temperature`, as JSON:

```text
FROM=$(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%S.000Z)
TO=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
curl -s "http://localhost:17665/retrieval/data/getData.json?pv=DEMO:Temperature&from=$FROM&to=$TO" | python3 -m json.tool | head -40
```

The reply is a JSON list whose first entry starts with `"meta"`, holding `"name": "DEMO:Temperature"` and its units in “EGU”, followed by `"data"`: one entry per sample, with the time in `"secs"` (seconds since 1970, UTC) and the value in `"val"`. The values should rise while the heater was on. Repeat with `pv=DEMO:Heartbeat`: consecutive samples should be about one second and one count apart.

The time range is in UTC (the `Z` at its end), as is every time the archiver stores ([Fetch data](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/fetch-data.html)).

### Step 6: Look at the stored files

The engine writes its buffers to the short-term store about every 10 seconds:

```text
ls -lR /var/lib/archappl/sts | head -20
```

There should be a folder `DEMO` with one file per PV and hour, such as `Temperature:2026_12_18_14.pb`, owned by `epics` and growing. The hour in the name is in UTC. An hour or so later, the hour’s files move to `/var/lib/archappl/mts`.

### Step 7: Check that archiving survives a restart

```text
sudo systemctl restart archappl
journalctl -u archappl -f
```

Wait for `All components in this appliance have started up`, stop following the log with Ctrl+C, and check the status again as in Step 3. All five PVs should be `Being archived` again at once, with no new `Initial sampling`: the archiver read their settings back from MariaDB. Read the history again as in Step 5: it should hold the samples from before the restart, with a gap of the minutes the archiver was down.

### Step 8: Plot the history in Phoebus

The Phoebus Data Browser reads archived data from the retrieval web app with the `pbraw` protocol, the archiver’s `data_retrieval_url` with `http` replaced by `pbraw` ([CS-Studio](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/cstudio.html)). Add these two lines to Phoebus’s site settings, `/opt/epics/extensions/phoebus/settings.ini`, using the archiver host’s name in place of `localhost` on other hosts:

```text
# Archived data: the EPICS Archiver Appliance.
org.csstudio.trends.databrowser3/urls=pbraw://localhost:17665/retrieval|Archiver
org.csstudio.trends.databrowser3/archives=pbraw://localhost:17665/retrieval|Archiver
```

`urls` lists the archives offered when searching for PVs; `archives` are the ones a newly added PV reads from. Restart Phoebus, then:

1. Open the menu Applications, Display, Data Browser.
2. Right-click the plot, choose Add PV and enter `DEMO:Temperature`.
3. Check that the time axis shows the last hour, the Data Browser’s default; zoom out if the heater was switched on earlier.

The plot should show the temperature from before Phoebus was started, read from the archive, joined to the live values.

## Sources

Archiver Appliance 2.5.0, from the release and the documentation at the `2.5.0` tag:

- [Release 2.5.0](https://github.com/archiver-appliance/epicsarchiverap/releases/tag/2.5.0): release notes, Java 25 requirement, release file and checksum
- [Quickstart](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/tutorials/quickstart.html) and [Install Guide](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/tutorials/installguide.html)
- [System requirements](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/system-requirements.html), [Environment variables](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/references/env-vars.html), [Configuration](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/configuration.html)
- [Setting up Tomcat](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/tomcat-setup.html), [Installing MySQL](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/mysql-setup.html), [Deploying the archiver appliance](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/guides/deployment.html)
- [Storage](https://epicsarchiver.readthedocs.io/en/2.5.0/sysadmin/explanations/storage.html), [Policies](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/policies.html), [SCAN vs MONITOR](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/explanations/scan-vs-monitor.html)
- [Submit a PV for archiving](https://epicsarchiver.readthedocs.io/en/2.5.0/manager/tutorials/submit-pv.html), [Fetch data](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/fetch-data.html), [CS-Studio](https://epicsarchiver.readthedocs.io/en/2.5.0/reader/guides/cstudio.html)
- The archiver source at the `2.5.0` tag: `build.gradle.kts` (Java 25 toolchain, release contents), `Dockerfile` and `docker/` (single-Tomcat layout with MariaDB), the default `policies.py` and `archappl.properties`

Other software:

- [Apache Tomcat 10.1 documentation](https://tomcat.apache.org/tomcat-10.1-doc/): `CATALINA_HOME` and `CATALINA_BASE`, Host attributes; [Which Tomcat version](https://tomcat.apache.org/whichversion.html): Servlet API versions of Tomcat 10.1 and 11
- [Ubuntu package tomcat10-common](https://packages.ubuntu.com/noble/tomcat10-common): file lists of `tomcat10-common` and `tomcat10-user` 10.1.63, read from the packages
- [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html): `StateDirectory` and `CacheDirectory`
- [Phoebus Data Browser](https://control-system-studio.readthedocs.io/en/latest/app/databrowser/doc/index.html)
- Ubuntu 24.04 package versions (`openjdk-25-jdk-headless` 25.0.5, `tomcat10-common` 10.1.63, `mariadb-server` 10.11) checked with `apt-cache policy` on the Ubuntu 24.04 test workstation, 18 December 2026

Related OSL reports: EPICS Host Configuration Design, OPC UA Demo IOC, Phoebus Installation and First Screen.
