# EPICS Base, Modules & IOCs Build

7\. December 2026 · Alan Greer, Observatory Sciences

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 7 December 2026 | Initial report for discussion |
| 0.2 | 10 December 2026 | Updated open62541 library build and corresponding opcua EPICS module build configuration. |
| 0.3 | 21 December 2026 | Added EPICS support modules defined as required from the Osprey DCS materials documentation |

## Introduction

This report describes how EPICS base and the EPICS support modules are built on a host set up as in the EPICS Host Configuration Design, and how an IOC application is created, built and run, so every host carries the same build and NASA engineers can repeat it.

- Purpose: a repeatable build of EPICS base and the support modules, and a common way to create, build and run IOCs.
- Scope: the components and versions to build, the extra OS packages they need, the build conventions, the structure of an EPICS application, IOC startup and the IOC shell, and the command-line tools for checking PVs.
- Prerequisite: a host prepared with the EPICS Host Configuration Design, Appendix A: accounts and groups, `/opt/epics` with its permissions, the OS packages and `/etc/profile.d/epics.sh`.
- Out of scope: Phoebus and other operator interface tools, areaDetector, the motor module, and running IOCs as services (covered in the host configuration design).

## What gets built

Base and the support modules are built from their release archives on GitHub, in the order below; each one needs the components it depends on to be built first. Base 7.0.10 replaces 7.0.8, the version named in the host configuration design.  All support modules depend on Base.

| Component | Version | Location | Depends on |
| --- | --- | --- | --- |
| EPICS base | 7.0.10 | `/opt/epics/base/7.0.10` | OS packages only |
| sequencer | R2-2-9 | `/opt/epics/support/sequencer/R2-2-9` |  |
| sscan | R2-11-6 | `/opt/epics/support/sscan/R2-11-6` | sequencer |
| calc | R3-7-5 | `/opt/epics/support/calc/R3-7-5` | sequencer, sscan |
| asyn | R4-45 | `/opt/epics/support/asyn/R4-45` | sequencer |
| autosave | R5-11 | `/opt/epics/support/autosave/R5-11` |  |
| busy | R1-7-5 | `/opt/epics/support/busy/R1-7-5` | asyn, autosave |
| StreamDevice | 2.8.26 | `/opt/epics/support/StreamDevice/2.8.26` | asyn, calc, PCRE (OS package) |
| iocStats | 4.0.1 | `/opt/epics/support/iocStats/4.0.1` | sequencer |
| modbus | R3-5 | `/opt/epics/support/modbus/R3-5` | asyn |
| pcas | 4.13.3 | `/opt/epics/support/pcas/4.13.3` | sequencer |
| RecSync (reccaster) | 1.9.7 | `/opt/epics/support/reccaster/1.9.7` |  |
| caPutLog | R4.2 | `/opt/epics/support/caPutLog/R4.2` |  |
| pvxs | 1.4.0 | `/opt/epics/support/pvxs/1.4.0` | libevent (OS package) |
| opcua | v0.11.2 | `/opt/epics/support/opcua/v0.11.2` | open62541, libxml2 (OS package) |

What each module provides:

- sequencer: the State Notation Language (SNL) compiler and runtime, for state machines that run inside an IOC.
- sscan: scan records that step positioners and record detectors.
- calc: extended calculation records (such as `scalcout`, `acalcout` and `transform`) used by many other modules.
- asyn: the standard driver framework for serial, TCP/IP, GPIB and other device communication.
- autosave: saves selected PV values while the IOC runs and restores them when it restarts.
- busy:
- StreamDevice: device support for message-based (ASCII or binary) protocols, through asyn.
- iocStats: provides support for records that show health and status of an IOC, plus a few IOC control records.
- modbus: device support for PLCs and hardware that support the Modbus protocol over TCP, serial RTU, and serial ASCII links.
- pcas: Portable Channel Access Server C++ libraries, split off from EPICS base as a seperate module for EPICS 7.
- reccaster: module that facilitates communication between IOCs and servers implemented the RecSync protocal.  This support module is part of the RecSync project which includes a standalone server.
- caPutLog: provides logging for Channel Access and PV Access put operations.
- pvxs: the newer PV Access library, its command-line tools (`pvxget`, `pvxput`, `pvxmonitor` and others) and QSRV 2, its PV Access server for IOCs. Base includes the older pvAccess implementation.
- open62541 and opcua: device support for OPC UA servers, such as PLCs. opcua is built on the open62541 client library.

## Additional operating system packages

The host configuration design already installs the build tools and libraries that base and most modules need (`build-essential`, `perl`, `re2c`, `libreadline-dev`, `libtirpc-dev`, `libpcre3-dev` and `libevent-dev`), and the PCRE symbolic link that StreamDevice needs. The OPC UA modules need a few more, installed with sudo by an engineer:

- `cmake`: builds open62541, which uses CMake rather than the EPICS build system
- `pkg-config`: lets builds find the compile and link options of installed libraries
- `libssl-dev`: OpenSSL, for encrypted and signed OPC UA connections
- `libxml2-dev`: XML parser used by the opcua module

## Build conventions

The build follows the layout and working practice of the host configuration design: base and each module go into their own version directory under `/opt/epics`, and an engineer builds them as themselves, never with sudo.

Layout:

- Release archives are downloaded to `~/downloads` in the engineer's home directory. They are not needed after the build, but keeping them makes a rebuild possible without network access.
- Each archive is unpacked into `/opt/epics/support/<module>`, and the directory it creates (for example `asyn-R4-45`) is renamed to the version (`R4-45`).
- Modules are built in place: `make` writes `bin`, `lib`, `include`, `db` and `dbd` inside the version directory, and IOCs use them from there.
- open62541 is the exception: it is built with CMake in `~/downloads` and installed into its version directory, which holds only `include` and `lib`.

Configuring each module:

- `configure/RELEASE.local` names EPICS base and the exact version directory of every module it depends on. It overrides `configure/RELEASE`, which is shipped with the module and left unchanged.
- Every `RELEASE.local` also sets `SUPPORT=/opt/epics/support`. The shipped `RELEASE` files define `SUPPORT` and some module paths with their authors' own locations, and the build compares these across modules.
- All modules must name the same versions. Before compiling, the build checks the `RELEASE` files of a module and of everything it depends on (`checkRelease`), and stops if two of them point at different copies of the same thing.
- `configure/CONFIG_SITE.local` holds local build options. Only asyn and opcua need any here.
- Moving to a new base release means building every module again against it, into new version directories, and then moving IOCs across one at a time, as the host configuration design describes.

Known build issues and their fixes:

| Module | Issue | Fix |
| --- | --- | --- |
| asyn | VXI-11 support needs Sun RPC, which is no longer part of glibc on Ubuntu | Set `TIRPC=YES` in `configure/CONFIG_SITE` to use `libtirpc` |
| StreamDevice | Looks for PCRE in `/usr/lib/linux-x86_64`; Ubuntu installs it in `/usr/lib/x86_64-linux-gnu` | Symbolic link, created in Appendix A, Step 2 of the host configuration design |
| opcua | `unitTestApp` needs Google Test, which is not installed | Leave `unitTestApp` out of the top-level `Makefile` |
| opcua | Must be told where open62541 is installed | `configure/CONFIG_SITE.local` names its version directory. The opcua library records that location, so no system library path or `ldconfig` is needed |

## EPICS application structure

An IOC application is a directory tree created by `makeBaseApp.pl`, the standard tool supplied with EPICS base. It creates the directories, Makefiles and startup script from a template. Engineers create and develop applications in their home directories and deploy them to `/opt/epics/iocs`, as in the host configuration design.

makeBaseApp.pl options:

| Option | Purpose |
| --- | --- |
| `-t <template>` | The template to use. Base provides `ioc`, `example`, `support`, `caClient` and `caPerl`; this document uses `ioc` |
| `-i` | Create an `iocBoot` area, with a startup script for one IOC |
| `-l` | List the available templates |
| `-a <arch>` | Set the target architecture, for example `linux-x86_64` |
| `-b <base>` | The EPICS base to use (default: the base that `makeBaseApp.pl` belongs to) |
| `-T <top>` | Top directory of a site's own templates (or set `EPICS_MBA_TEMPLATE_TOP`) |
| `-d` | Verbose output for debugging |

Sites often make their own template, for example to add directories for operator screens or StreamDevice protocol files. The stock `ioc` template is enough to start with.

Source directories, for an application called `test`:

```
test
├── configure
├── iocBoot
│   └── ioctest
└── testApp
    ├── Db
    └── src
```

| Directory | Contents |
| --- | --- |
| `configure` | Build rules for the application. `RELEASE` names EPICS base and the exact version of every support module the IOC uses. `RELEASE.local` holds an engineer's local overrides, such as a development copy of a module, and is not committed |
| `testApp/Db` | Record databases (`.db`), templates (`.template`) and substitution files (`.substitutions`) |
| `testApp/src` | C and C++ source, State Notation Language programs (`.stt`), database definition files (`.dbd`), and the `Makefile` that says which support modules are linked into the IOC |
| `iocBoot/ioctest` | The IOC's startup script `st.cmd`, and a `Makefile` that writes `envPaths`, the absolute paths of the application and of every module it uses |

Source and built files:

- Every directory has a `Makefile`, so `make` builds everything below the directory it is run in.
- The source directories go into version control (Git). Built files are created by `make` and are never committed.
- `make` creates `bin/linux-x86_64` (the IOC program), `db` (databases, including those expanded from templates and substitutions), `dbd` (the single database definition file for the IOC, combined from base and every module) and `lib` (libraries; empty for an IOC that builds none). It also writes `O.*` directories of intermediate files.
- `make clean uninstall` removes everything that `make` created.

A `.gitignore` file at the top of each application keeps built files, and the IOC shell's command history, out of Git:

```
# EPICS generated directories
O.*/
bin/
lib/
db/
dbd/
iocBoot/*/envPaths
.iocsh_history
```

Using a support module in an IOC:

- Name the module's version directory in `configure/RELEASE`, for example `ASYN = $(SUPPORT)/asyn/R4-45`, with `SUPPORT = /opt/epics/support` above it.
- In `testApp/src/Makefile`, add the module's database definitions and library, for example `test_DBD += asyn.dbd` and `test_LIBS += asyn`. Libraries are listed before `$(EPICS_BASE_IOC_LIBS)`.
- Run `make` again. The module's path then also appears in `envPaths`, so the startup script can use it.

## IOC startup and the IOC shell

On Linux an IOC is an ordinary program, built in `bin/linux-x86_64`. It is started with its startup script; the IOC shell reads the script, loads the IOC, then waits for commands at its `epics>` prompt. A development IOC runs this way in a terminal; a deployed IOC runs the same script under procServ and systemd, as in the host configuration design.

```bash
cd ~/test/iocBoot/ioctest
../../bin/linux-x86_64/test st.cmd
```

The startup script made by the `ioc` template, with the database line enabled:

```
#!../../bin/linux-x86_64/test

< envPaths

cd "${TOP}"

## Register all support components
dbLoadDatabase "dbd/test.dbd"
test_registerRecordDeviceDriver pdbbase

## Load record instances
dbLoadRecords("db/test.db","user=alice")

cd "${TOP}/iocBoot/${IOC}"
iocInit
```

| Line | What it does |
| --- | --- |
| `< envPaths` | Reads `envPaths`, which sets `TOP`, `IOC`, `EPICS_BASE` and the path of each support module |
| `dbLoadDatabase "dbd/test.dbd"` | Loads the database definitions: record types, device support and drivers available to this IOC |
| `test_registerRecordDeviceDriver pdbbase` | Registers the compiled support code that those definitions name |
| `dbLoadRecords("db/test.db","user=alice")` | Loads the record instances, replacing each macro with the value given |
| `iocInit` | Starts the IOC: records begin processing and PVs are served on the network |

Macro substitution:

- The second argument of `dbLoadRecords` sets macros: `"user=alice"` replaces every `$(user)` (or `${user}`) in the database with `alice`.
- This lets one database serve several IOCs or devices with different PV names. Two IOCs that serve the same PV names on one network conflict, and clients connect to either one.

Common IOC shell commands:

| Command | Purpose |
| --- | --- |
| `dbl` | List all records |
| `dbgrep "<pattern>"` | List records whose names match a pattern, for example `dbgrep "*counter*"` |
| `dbpr "<record>", <level>` | Print a record's fields; the interest level 0 to 4 sets how many |
| `dbgf "<pv>"` | Get the value of a field |
| `dbpf "<pv>", "<value>"` | Put a value to a field |
| `help`, `help db*` | List all shell commands, or those matching a pattern |
| `exit` | Stop the IOC |

## Checking PVs from the command line

Base includes command-line clients for Channel Access (`caget`, `caput`, `camonitor`, `cainfo`) and PV Access (`pvget`, `pvput`, `pvmonitor`, `pvinfo`); pvxs adds its own `pvx*` versions. They find PVs by broadcast on the isolated LAN, so they work from any host with no extra settings. Every tool prints its options with `-h`, and all apart from `caput` accept several PV names.

| Tool | Use | Useful options |
| --- | --- | --- |
| `cainfo` | Where a PV is served from: the host that answered, access rights, data type and element count |  |
| `caget` | Read the current value | `-a`: wide mode, with timestamp, status and severity<br>`-f<N>`, `-e<N>`: fixed or exponential format with N digits |
| `camonitor` | Print every update until stopped with Ctrl+C | Same formatting options as `caget`<br>`-t<key>`: timestamps; `s` server or `c` client time, combined with `r` relative, `i` incremental or `I` incremental per PV |
| `caput` | Write a value; prints the old and new values | `-l`: long mode, with timestamps<br>`-c`: wait for processing to finish<br>`-w<seconds>`: how long to wait |

For example, against the IOC from Appendix B:

```console
$ caget -a alice:counter
alice:counter                  2026-12-07 11:26:02.235275 4
$ caput alice:setpoint 250
Old : alice:setpoint                 0
New : alice:setpoint                 100
```

The setpoint is limited to 100 by its record, so the IOC stores 100 rather than 250.

## Appendix A: Build tutorial

Step by step, the commands that build EPICS base and the support modules on a host prepared with the EPICS Host Configuration Design, Appendix A. They are run in the order given by an engineer (a member of the `engineers` group) in a login shell, as themselves; only Steps 1 and 2 use sudo. Each module is built only after the modules it depends on.

### Step 1: Install the additional OS packages

The packages listed in Additional operating system packages:

```bash
sudo apt install cmake pkg-config libssl-dev libxml2-dev
```

Check that the PCRE link from the host setup is in place, since StreamDevice needs it:

```bash
ls -ld /usr/lib/linux-x86_64
```

The output should end in `/usr/lib/linux-x86_64 -> /usr/lib/x86_64-linux-gnu`.

### Step 2: Point the login environment at base 7.0.10

`/etc/profile.d/epics.sh` from the host setup names the base release in use. Change it to 7.0.10:

```bash
sudo sed -i 's/^EPICS_BASE_VERSION=.*/EPICS_BASE_VERSION=7.0.10/' /etc/profile.d/epics.sh
```

Log out and back in, then check:

```bash
env | grep EPICS_BASE
```

The output should show `EPICS_BASE=/opt/epics/base/7.0.10`.

### Step 3: Build EPICS base

Download the release archive, unpack it into its version directory and build it in place. The build takes several minutes:

```bash
mkdir -p ~/downloads
cd ~/downloads
curl -L -O \
  https://github.com/epics-base/epics-base/releases/download/R7.0.10/base-7.0.10.tar.gz
tar -xzf base-7.0.10.tar.gz -C /opt/epics/base
mv /opt/epics/base/base-7.0.10 /opt/epics/base/7.0.10
cd /opt/epics/base/7.0.10
make -j$(nproc)
```

Check that the tools are found and work:

```bash
which softIoc caget
caget blah
```

`which` should show both under `/opt/epics/base/7.0.10/bin/linux-x86_64`, and `caget` should report `Channel connect timed out: 'blah' not found.` (there is no PV called `blah`).

### Step 4: Build sequencer

The State Notation Language compiler and runtime. It depends only on base.

```bash
cd ~/downloads
curl -L -o sequencer-R2-2-9.tar.gz \
  https://github.com/epics-modules/sequencer/archive/refs/tags/R2-2-9.tar.gz
mkdir -p /opt/epics/support/sequencer
tar -xzf sequencer-R2-2-9.tar.gz -C /opt/epics/support/sequencer
mv /opt/epics/support/sequencer/sequencer-R2-2-9 /opt/epics/support/sequencer/R2-2-9
cd /opt/epics/support/sequencer/R2-2-9
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64 bin/linux-x86_64
```

`lib/linux-x86_64` should list `libseq.so` and `libpv.so`, and `bin/linux-x86_64` should list `snc`, the compiler.

### Step 5: Build sscan

```bash
cd ~/downloads
curl -L -o sscan-R2-11-6.tar.gz \
  https://github.com/epics-modules/sscan/archive/refs/tags/R2-11-6.tar.gz
mkdir -p /opt/epics/support/sscan
tar -xzf sscan-R2-11-6.tar.gz -C /opt/epics/support/sscan
mv /opt/epics/support/sscan/sscan-R2-11-6 /opt/epics/support/sscan/R2-11-6
cd /opt/epics/support/sscan/R2-11-6
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
SNCSEQ=$(SUPPORT)/sequencer/R2-2-9
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libsscan.so`.

### Step 6: Build calc

```bash
cd ~/downloads
curl -L -o calc-R3-7-5.tar.gz \
  https://github.com/epics-modules/calc/archive/refs/tags/R3-7-5.tar.gz
mkdir -p /opt/epics/support/calc
tar -xzf calc-R3-7-5.tar.gz -C /opt/epics/support/calc
mv /opt/epics/support/calc/calc-R3-7-5 /opt/epics/support/calc/R3-7-5
cd /opt/epics/support/calc/R3-7-5
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
SNCSEQ=$(SUPPORT)/sequencer/R2-2-9
SSCAN=$(SUPPORT)/sscan/R2-11-6
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libcalc.so`.

### Step 7: Build asyn

asyn's VXI-11 support needs Sun RPC, which Ubuntu provides in `libtirpc`. Enabling `TIRPC` in `configure/CONFIG_SITE` before the build tells asyn to use it.

```bash
cd ~/downloads
curl -L -o asyn-R4-45.tar.gz \
  https://github.com/epics-modules/asyn/archive/refs/tags/R4-45.tar.gz
mkdir -p /opt/epics/support/asyn
tar -xzf asyn-R4-45.tar.gz -C /opt/epics/support/asyn
mv /opt/epics/support/asyn/asyn-R4-45 /opt/epics/support/asyn/R4-45
cd /opt/epics/support/asyn/R4-45
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
SNCSEQ=$(SUPPORT)/sequencer/R2-2-9
EPICS_BASE=/opt/epics/base/7.0.10
EOF
sed -i 's|# TIRPC=YES|TIRPC=YES|' configure/CONFIG_SITE
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libasyn.so`, together with several test libraries.

### Step 8: Build autosave

```bash
cd ~/downloads
curl -L -o autosave-R5-11.tar.gz \
  https://github.com/epics-modules/autosave/archive/refs/tags/R5-11.tar.gz
mkdir -p /opt/epics/support/autosave
tar -xzf autosave-R5-11.tar.gz -C /opt/epics/support/autosave
mv /opt/epics/support/autosave/autosave-R5-11 /opt/epics/support/autosave/R5-11
cd /opt/epics/support/autosave/R5-11
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libautosave.so`.

### Step 9: Build busy

```bash
cd ~/downloads
curl -L -o busy-R1-7-5.tar.gz \
 https://github.com/epics-modules/busy/archive/refs/tags/R1-7-5.tar.gz
mkdir -p /opt/epics/support/busy
tar -xzf busy-R1-7-5.tar.gz -C /opt/epics/support/busy
mv /opt/epics/support/busy/busy-R1-7-5 /opt/epics/support/busy/R1-7-5
cd /opt/epics/support/busy/R1-7-5
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
ASYN=$(SUPPORT)/asyn/R4-45
AUTOSAVE=$(SUPPORT)/autosave/R5-11
BUSY=$(SUPPORT)/busy/R1-7-5
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libbusy.so`.

### Step 10: Build StreamDevice

`PCRE=/usr` points StreamDevice at the system PCRE library, found through the link checked in Step 1.

```bash
cd ~/downloads
curl -L -o StreamDevice-2.8.26.tar.gz \
  https://github.com/paulscherrerinstitute/StreamDevice/archive/refs/tags/2.8.26.tar.gz
mkdir -p /opt/epics/support/StreamDevice
tar -xzf StreamDevice-2.8.26.tar.gz -C /opt/epics/support/StreamDevice
mv /opt/epics/support/StreamDevice/StreamDevice-2.8.26 /opt/epics/support/StreamDevice/2.8.26
cd /opt/epics/support/StreamDevice/2.8.26
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
ASYN=$(SUPPORT)/asyn/R4-45
CALC=$(SUPPORT)/calc/R3-7-5
PCRE=/usr
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libstream.so`.

### Step 11: Build iocStats

```bash
cd ~/downloads
curl -L -o iocStats-4.0.1.tar.gz \
 https://github.com/epics-modules/iocStats/archive/refs/tags/4.0.1.tar.gz
mkdir -p /opt/epics/support/iocStats
tar -xzf iocStats-4.0.1.tar.gz -C /opt/epics/support/iocStats
mv /opt/epics/support/iocStats/iocStats-4.0.1 /opt/epics/support/iocStats/4.0.1
cd /opt/epics/support/iocStats/4.0.1
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
SNCSEQ=$(SUPPORT)/sequencer/R2-2-9
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libdevIocStats.so`.

### Step 12: Build modbus

```bash
cd ~/downloads
curl -L -o modbus-R3-5.tar.gz \
 https://github.com/epics-modules/modbus/archive/refs/tags/R3-5.tar.gz
mkdir -p /opt/epics/support/modbus
tar -xzf modbus-R3-5.tar.gz -C /opt/epics/support/modbus
mv /opt/epics/support/modbus/modbus-R3-5 /opt/epics/support/modbus/R3-5
cd /opt/epics/support/modbus/R3-5
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
ASYN=$(SUPPORT)/asyn/R4-45
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libmodbus.so`.

### Step 13: Build PCAS

```bash
cd ~/downloads
curl -L -o pcas-v4.13.3.tar.gz \
 https://github.com/epics-modules/pcas/archive/refs/tags/v4.13.3.tar.gz 
mkdir -p /opt/epics/support/pcas
tar -xzf pcas-v4.13.3.tar.gz -C /opt/epics/support/pcas
mv /opt/epics/support/pcas/pcas-4.13.3 /opt/epics/support/pcas/4.13.3
cd /opt/epics/support/pcas/4.13.3
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
SNCSEQ=$(SUPPORT)/sequencer/R2-2-9
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libcas.so`.

### Step 14: Build reccaster

```bash
cd ~/downloads
curl -L -o reccaster-1.9.7.tar.gz \
 https://github.com/ChannelFinder/reccaster/archive/refs/tags/1.9.7.tar.gz
mkdir -p /opt/epics/support/reccaster
tar -xzf reccaster-1.9.7.tar.gz -C /opt/epics/support/reccaster
mv /opt/epics/support/reccaster/reccaster-1.9.7 /opt/epics/support/reccaster/1.9.7
cd /opt/epics/support/reccaster/1.9.7
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libreccaster.so`.

### Step 15: Build caPutLog

```bash
cd ~/downloads
curl -L -o caPutLog-R4.2.tar.gz \
 https://github.com/epics-modules/caPutLog/archive/refs/tags/R4.2.tar.gz
mkdir -p /opt/epics/support/caPutLog
tar -xzf caPutLog-R4.2.tar.gz -C /opt/epics/support/caPutLog
mv /opt/epics/support/caPutLog/caPutLog-R4.2 /opt/epics/support/caPutLog/R4.2
cd /opt/epics/support/caPutLog/R4.2
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64
```

The output should list `libdevIocStats.so`.

### Step 16: Build pvxs

```bash
cd ~/downloads
curl -L -o pvxs-1.4.0.tar.gz \
  https://github.com/epics-base/pvxs/archive/refs/tags/1.4.0.tar.gz
mkdir -p /opt/epics/support/pvxs
tar -xzf pvxs-1.4.0.tar.gz -C /opt/epics/support/pvxs
mv /opt/epics/support/pvxs/pvxs-1.4.0 /opt/epics/support/pvxs/1.4.0
cd /opt/epics/support/pvxs/1.4.0
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
make -j$(nproc)
```

Check:

```bash
ls lib/linux-x86_64 bin/linux-x86_64
```

`lib/linux-x86_64` should list `libpvxs.so` and `libpvxsIoc.so`, and `bin/linux-x86_64` the `pvx*` tools and `softIocPVX`.

### Step 17: Build open62541

open62541 is a C library built with CMake. It is configured as a shared library with encryption through OpenSSL and with the client features opcua uses, then installed into its version directory, so no sudo is needed. Download and unpack it, and make a build directory:

```bash
cd ~/downloads
curl -L -o open62541-v1.3.19.tar.gz \
  https://github.com/open62541/open62541/archive/refs/tags/v1.3.19.tar.gz
tar -xzf open62541-v1.3.19.tar.gz
mkdir open62541-1.3.19/build
cd open62541-1.3.19/build
```

Configure, build and install:

```bash
cmake \
  -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DUA_ENABLE_ENCRYPTION=OPENSSL \
  -DUA_ENABLE_SUBSCRIPTIONS=ON \
  -DUA_ENABLE_SUBSCRIPTIONS_EVENTS=ON \
  -DUA_ENABLE_METHODCALLS=ON \
  -DUA_ENABLE_DA=ON \
  -DUA_NAMESPACE_ZERO=REDUCED \
  -DUA_ENABLE_AMALGAMATION=OFF \
  -DUA_ENABLE_HISTORIZING=OFF \
  -DUA_ENABLE_PUBSUB=OFF \
  -DUA_ENABLE_DISCOVERY=OFF \
  -DUA_ENABLE_DIAGNOSTICS=OFF \
  -DUA_ENABLE_JSON_ENCODING=OFF \
  -DUA_MULTITHREADING=0 \
  -DUA_LOGLEVEL=300 \
  -DUA_BUILD_EXAMPLES=OFF \
  -DUA_BUILD_TOOLS=OFF \
  -DUA_BUILD_UNIT_TESTS=OFF \
  ..
make -j$(nproc)
sudo make install
```

Check:

```bash
ls /usr/local/lib/
```

The output should list `libopen62541.so`, `libopen62541.so.1` and `libopen62541.so.1.3.19`. The build directory in `~/downloads` can be deleted afterwards.

### Step 18: Build opcua

opcua's `unitTestApp` needs Google Test, which is not installed, so it is left out of the top-level `Makefile`. `configure/CONFIG_SITE.local` tells opcua where open62541 is installed:

```bash
cd ~/downloads
curl -L -o opcua-v0.11.2.tar.gz \
  https://github.com/epics-modules/opcua/archive/refs/tags/v0.11.2.tar.gz
mkdir -p /opt/epics/support/opcua
tar -xzf opcua-v0.11.2.tar.gz -C /opt/epics/support/opcua
mv /opt/epics/support/opcua/opcua-0.11.2 /opt/epics/support/opcua/v0.11.2
cd /opt/epics/support/opcua/v0.11.2
```

Now edit the main Makefile in the top level directory of the module and add a line to filter out the unitTestApp directory:

```makefile
DIRS += $(filter-out unitTestApp, $(wildcard *App))
```

Next, create a file called RELEASE.local inside the configure directory and provide the locations of the support and base directories:

```bash
cat > configure/RELEASE.local <<'EOF'
SUPPORT=/opt/epics/support
EPICS_BASE=/opt/epics/base/7.0.10
EOF
```

Now create a file called CONFIG_SITE.local inside the configure directory and set up all of the required flags for building against the open62541 library:

```bash
cat > configure/CONFIG_SITE.local <<'EOF'
OPEN62541 = /usr/local/
OPEN62541_DEPLOY_MODE = PROVIDED
OPEN62541_LIB_DIR = $(OPEN62541)/lib
OPEN62541_SHRLIB_DIR = $(OPEN62541)/lib
OPEN62541_USE_CRYPTO = YES
OPEN62541_USE_XMLPARSER = YES
EOF
```

Finally, build the support module:

```bash
make -j$(nproc)
```

Check that the library was built and finds open62541:

```bash
ls lib/linux-x86_64
ldd lib/linux-x86_64/libopcua.so | grep open62541
```

The first should list `libopcua.so`, and the second should show `libopen62541.so.1 => /usr/local/lib/libopen62541.so.1`.

### Step 19: Check the whole build

Check that every module has built its libraries:

```bash
for m in sequencer/R2-2-9 sscan/R2-11-6 calc/R3-7-5 asyn/R4-45 autosave/R5-11 \
         busy/R1-7-5 StreamDevice/2.8.26 iocStats/4.0.1 modbus/R3-5 pcas/4.13.3 \
         reccaster/1.9.7 caPutLog/R4.2 pvxs/1.4.0 opcua/v0.11.2; do
  if ls /opt/epics/support/$m/lib/linux-x86_64/*.so > /dev/null 2>&1; then
    echo "OK       $m"
  else
    echo "MISSING  $m"
  fi
done
```

Every line should start with `OK`. The host is now ready for engineers to build IOCs against base and the support modules.

## Appendix B: First IOC tutorial

Step by step, an engineer creates a small IOC called `test` in their home directory, builds it, runs it and tests it from the command line, then adds a support module to it. The examples use the account `alice`; replace it with your own user name.

### Step 1: Create the application

```bash
mkdir -p ~/test
cd ~/test
makeBaseApp.pl -t ioc test
makeBaseApp.pl -i -t ioc test
```

The second command asks which application the IOC should boot; press Enter to accept `test`. Then check:

```bash
find . -type d
```

The output should list `configure`, `testApp/Db`, `testApp/src` and `iocBoot/ioctest`.

### Step 2: Add a database

Create `testApp/Db/test.db` with two records: a counter that counts from 0 to 9 once a second, and a setpoint limited to 0 to 100:

```bash
cat > testApp/Db/test.db <<'EOF'
record(calc, "$(user):counter") {
    field(DESC, "Counts 0 to 9, once a second")
    field(SCAN, "1 second")
    field(CALC, "(A<9)?A+1:0")
    field(INPA, "$(user):counter")
}

record(ao, "$(user):setpoint") {
    field(DESC, "A setpoint limited to 0-100")
    field(EGU,  "V")
    field(PREC, "2")
    field(DRVL, "0")
    field(DRVH, "100")
}
EOF
```

Tell `make` to install the database, and enable the line in the startup script that loads it (the template has filled in your user name for the `user` macro):

```bash
sed -i 's|^#DB += xxx.db|DB += test.db|' testApp/Db/Makefile
sed -i 's|^#dbLoadRecords("db/test.db"|dbLoadRecords("db/test.db"|' iocBoot/ioctest/st.cmd
```

### Step 3: Build the IOC

```bash
make
ls bin/linux-x86_64 db dbd
```

The output should list the program `test`, the database `test.db` and the definition file `test.dbd`.

### Step 4: Run the IOC

```bash
cd iocBoot/ioctest
chmod +x st.cmd
./st.cmd
```

`st.cmd` starts with a `#!` line naming the IOC program, so once it is executable it can be run directly. The IOC prints the commands it runs, ends with `iocRun: All initialization complete` and shows the `epics>` prompt. Try the shell commands:

```
dbl
dbpr alice:setpoint
```

`dbl` should list `alice:setpoint` and `alice:counter`. Leave the IOC running for the next step.

### Step 5: Test the IOC from the command line

In a second terminal:

```bash
cainfo alice:setpoint
caget -a alice:counter
camonitor alice:counter
caput alice:setpoint 250
caput -l alice:setpoint 42.5
```

`cainfo` should show the PV as connected, with read and write access. `camonitor` should print a new value every second until stopped with Ctrl+C. The first `caput` should report `New` as 100, because the record limits the setpoint. Then type `exit` at the `epics>` prompt to stop the IOC.
