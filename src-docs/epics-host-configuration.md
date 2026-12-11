# EPICS Host Configuration Design

Nov 30, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 30 November 2026 | Initial report for discussion |
| 0.2 | 2 December 2026 | Added network configuration, development and deployment practice, and the host setup tutorial (Appendix A) |

## Introduction

This report defines how the Linux hosts that develop and run the EPICS control system are set up, so every host is built the same way and NASA engineers can maintain them.

- Purpose: a repeatable host configuration for development and deployment hosts.
- Scope: users and roles, file system layout and permissions, OS packages, the EPICS login environment, and IOC service deployment.
- Out of scope (to confirm): network design, IOC redundancy (covered in the redundant IOC proposal).

## Users, roles and permissions

Two roles: end users who run the operator screens, and engineers who develop, deploy and administer. Building and deploying EPICS needs no sudo.

| Role | Linux account or group | Can do | sudo |
| --- | --- | --- | --- |
| End user | Personal account, no extra groups | Start Phoebus and load the control system screens | No |
| Engineer | Personal account in group `engineers` | Develop, build and deploy EPICS to the production location; administer the host | Yes, for OS administration only (e.g. installing packages) |
| IOC service | `epics` service account: no login shell, no home directory | Runs the IOCs | No |

Account management:

- Accounts are local to each host; there is no known external directory service.
- Every account and group has the same UID and GID on every host. File ownership is stored as numbers, so matching IDs keep permissions correct on shared or copied files. To begin with, accounts are created by hand from the table below.
- The `epics` account runs the IOCs and can write only to the autosave area.
- Engineers' sudo rights are for OS administration; Ubuntu logs every sudo command to `/var/log/auth.log`.

Accounts and groups, identical on all hosts:

| Username or group | Type | Role | UID | GID | Supplementary groups |
| --- | --- | --- | --- | --- | --- |
| `engineers` | Group | Engineers |  |  |  |
| `epics` | Service account | IOC service |  |  |  |
| `rich` | User | Engineer | 1000 | 1000 | `engineers`, `sudo` |
|  | User | Engineer |  |  | `engineers`, `sudo` |
|  | User | End user |  |  |  |
|  | User | End user |  |  |  |

## File system layout and permissions

The EPICS installation lives under `/opt/epics`, owned by `root:engineers` with the setgid bit set (mode `2775`). Root creates it once; engineers then build and deploy as themselves without sudo, and end users and the `epics` service account can only read it. The IOC account must not own the code it runs.

| Location | Contents | Owner : group, mode | Engineers | End users and `epics` |
| --- | --- | --- | --- | --- |
| `/opt/epics` | Top of the production EPICS installation | `root:engineers`, `2775` (setgid) | Read, write | Read only |
| `/opt/epics/base/<version>` | EPICS base 7, one directory per release (e.g. `/opt/epics/base/7.0.8`): core libraries, the IOC runtime, command-line tools such as `caget` and `softIoc`, and the build system | Inherited from `/opt/epics` | Read, write | Read only |
| `/opt/epics/support/<module>/<version>` | Support modules built against base, such as asyn, StreamDevice, autosave and iocStats, one directory per module and release (e.g. `/opt/epics/support/asyn/R4-45`) | Inherited from `/opt/epics` | Read, write | Read only |
| `/opt/epics/extensions` | Tools outside base and the support modules, such as the Phoebus client | Inherited from `/opt/epics` | Read, write | Read only |
| `/opt/epics/iocs` | One directory per IOC: its startup script, databases and settings | Inherited from `/opt/epics` | Read, write | Read only |
| To be decided | Autosave files written by the running IOCs | `epics` | Read | `epics` writes; end users no access needed |

Layout and working practice:

- The setgid bit gives new files the `engineers` group, and default ACLs on `/opt/epics` keep them group-writable whatever each engineer's umask is (see Appendix A, Step 5).
- Engineers develop in their home directories and deploy releases into `/opt/epics`.
- Base and each support module are installed in a directory per version, so a new release can be built and tested beside the one in use and IOCs move to it one at a time. Each IOC's `configure/RELEASE` file names the exact versions it is built against. Extensions and IOCs are not split by version: each has a single directory.
- Autosave files live outside `/opt/epics`, so `epics` never writes to the code tree. IOC logs go to journald, not to files (see Service deployment).

## Operating system packages

Engineers install OS packages with sudo with apt on Ubuntu 24.04 LTS; EPICS itself is not installed from OS packages.

Packages by purpose:

- Build tools and libraries for EPICS base 7 and support modules: compiler, make, Perl, readline.
  - `build-essential`: C and C++ compilers and make
  - `perl`: used by the EPICS build system
  - `libreadline-dev`: command-line editing in the IOC shell
  - `libtirpc-dev`: RPC library needed to build asyn
  - `re2c`: needed to build the sequencer, which sscan, calc and motor depend on
  - `libpcre3-dev`: regular expression support in StreamDevice
  - `libevent-dev`: needed to build pvxs (PV Access)
- Java runtime for Phoebus.
  - `openjdk-21-jre`: Java 21 runtime
- General engineering tools: version control, editors, network diagnostics.
  - `git`: version control
  - `curl`: downloads release archives
  - `vim` and VS Code (`code`): editors. VS Code is not in the Ubuntu archive; install it from Microsoft's apt repository.
  - `tcpdump`, `iputils-ping`: network diagnostics
  - `telnet`: connects to an IOC's procServ console
- IOC service:
  - `procserv`: procServ, which runs each IOC under systemd (see Service deployment)
- Run-only hosts need the runtime packages; development hosts also need the build tools.
  - Development hosts, in addition: `build-essential`, `perl`, `re2c` and the development packages `libreadline-dev`, `libtirpc-dev`, `libpcre3-dev` and `libevent-dev`

## Network configuration

The development and deployment hosts are assumed to share a simple, isolated layer 2 LAN:

- Three or four hosts connected to one unmanaged switch, each with an address in a private IPv4 range.
- Every host reaches every other host directly, and UDP broadcasts pass between them. Channel Access and PV Access clients find PVs by broadcast, so no address lists are needed.
- The LAN is not connected to any other network on the site.

If hosts have a second network interface on the site network, decide for each one whether EPICS PVs should be visible on that interface, both for IOCs serving PVs and for clients searching for them. This depends on how the site network is set up and is still to be agreed. Options include a host firewall that blocks the EPICS ports on that interface, or limiting IOCs to the LAN interface with `EPICS_CAS_INTF_ADDR_LIST` (Channel Access) and `EPICS_PVAS_INTF_ADDR_LIST` (PV Access). With automatic address lists, clients on such a host also broadcast their searches on the site network.

EPICS settings for a simple, local and isolated LAN:

- `EPICS_CA_AUTO_ADDR_LIST` and `EPICS_PVA_AUTO_ADDR_LIST` are `YES`: clients search by broadcast on every interface.
- `EPICS_CA_ADDR_LIST` and `EPICS_PVA_ADDR_LIST` are not set.
- If the network changes (several subnets, routers, or access from the site network), these settings must be revisited.

## EPICS environment settings

Every user gets a working EPICS environment at login from `/etc/profile.d/epics.sh`, with no per-user setup. Login shells read it through `/etc/profile`.

| Variable | Value | Purpose |
| --- | --- | --- |
| `EPICS_BASE` | `/opt/epics/base/<version>`, the release in use | Location of EPICS base, used by builds and tools |
| `EPICS_HOST_ARCH` | `linux-x86_64` | Host architecture: selects binaries and build targets |
| `PATH` | Add `$EPICS_BASE/bin/$EPICS_HOST_ARCH` and the Phoebus launcher directory | Runs `caget`, `pvget`, `softIoc` and `phoebus` without full paths |
| `EPICS_CA_ADDR_LIST` | Not set on the isolated LAN (see Network configuration) | Where Channel Access clients search for PVs |
| `EPICS_CA_AUTO_ADDR_LIST` | `YES` on the isolated LAN | Whether Channel Access clients also search on all local network interfaces |
| `EPICS_PVA_ADDR_LIST` | Same as `EPICS_CA_ADDR_LIST` | Where PV Access clients search for PVs |
| `EPICS_PVA_AUTO_ADDR_LIST` | Same as `EPICS_CA_AUTO_ADDR_LIST` | As above, for PV Access |

- Engineers and end users get the same variables; only engineers build.
- IOCs started as system services do not read `/etc/profile.d/`; their environment is set in their service configuration.

## Development and deployment practice

EPICS base and the support modules are built once into `/opt/epics` and then stay unchanged until a new version is installed. Day-to-day work is on IOCs: engineers develop them in their home directories and deploy them to `/opt/epics/iocs` only once they work.

|  | Development IOC | Deployed IOC |
| --- | --- | --- |
| Location | Git clone in the engineer's home directory | `/opt/epics/iocs/<ioc>` |
| Runs as | The engineer's own account | The `epics` service account |
| Started by | The engineer, by hand in a terminal | Its systemd unit file, at boot |
| IOC shell | Directly in that terminal | Through procServ (using telnet command and port number) |
| Logs | The terminal | journald |
| Changes | Edited, built and rerun freely | Not edited in place; replaced by a new deployment |
| version | Work directly on git main branch - or feature/fix branch | Checked out git version number tag |

Practice:

- Base and support modules: each version is built once into `/opt/epics/base/<version>` or `/opt/epics/support/<module>/<version>` and left there. An update goes into a new version directory.
- Development: clone the IOC or support module repository into your home directory, build it against the installed base and support modules, run the IOC by hand in a terminal and work in its IOC shell.
- Never run a development IOC and the deployed copy of the same IOC at the same time. Both serve the same PV names, so clients would connect to either one. Stop the service before running the development copy, and stop the development copy before starting the service again.
- Deployment: only when the IOC works, install it into its directory under `/opt/epics/iocs` and start or restart its systemd service (see Service deployment).
- Deployed IOCs are not edited in place. Changes are made in the development copy and deployed again.

## Service deployment

Each IOC runs as a systemd service under the `epics` account. systemd starts procServ, procServ runs the IOC, and journald keeps the logs.

| Layer | Role |
| --- | --- |
| systemd unit file | One unit per IOC. Starts the IOC at boot, restarts it on failure, sets its user (`epics`), working directory and EPICS environment |
| procServ | Runs the IOC shell in the foreground under systemd and gives engineers console access to the running IOC |
| IOC | Runs from its directory under `/opt/epics/iocs` |
| journald | Captures the IOC console output that procServ writes to standard output; engineers read it with `journalctl -u <unit>` |

- Engineers install and enable unit files with sudo, as host administration.
- Logs are not written to files on disk, so there is no log location or log rotation to manage.

## Appendix A: Host setup tutorial

Step by step, the commands that prepare a fresh Ubuntu 24.04 LTS host for EPICS development. They are run in the order given by `rich`, the account created during the Ubuntu installation (Step 0). The other user names, UIDs and GIDs below are examples: take the real ones from the accounts table in Users, roles and permissions, and use the same values on every host.

### Step 0: Install Ubuntu and log in as rich

Install Ubuntu 24.04 LTS and, when the installer asks for a user, create the account `rich`. `rich` is the main developer and administrator of the whole system: the installer makes it the first account, with UID 1000 and a private group with GID 1000, and adds it to the `sudo` group.

Use `rich` as the installer account on every host, so it gets UID and GID 1000 everywhere. Log in as `rich` and check:

```bash
id rich
```

The output should show `uid=1000(rich) gid=1000(rich)` and the group `sudo`. `rich` joins the `engineers` group in Step 3, once that group exists.

### Step 1: Update the operating system

```bash
sudo apt update
sudo apt upgrade
```

If the upgrade installed a new kernel, `/var/run/reboot-required` exists; reboot before going on.

### Step 2: Install the OS packages

The packages listed in Operating system packages, plus `acl` for the `setfacl` command used in Step 5:

```bash
sudo apt install build-essential perl re2c libreadline-dev libtirpc-dev \
    libpcre3-dev libevent-dev openjdk-21-jre procserv \
    git curl vim tcpdump iputils-ping telnet acl
```

VS Code is installed separately from Microsoft's apt repository.

StreamDevice looks for the PCRE library under `/usr/lib/linux-x86_64` (named after the EPICS host architecture), but Ubuntu installs it in `/usr/lib/x86_64-linux-gnu`. A symbolic link lets the build find it:

```bash
sudo ln -sf /usr/lib/x86_64-linux-gnu /usr/lib/linux-x86_64
```

### Step 3: Create the groups

Groups come before accounts, because the accounts are added to them. Fixed GIDs keep file ownership the same on every host. Use IDs from 2000 up: Ubuntu hands out lower IDs automatically, and those differ between hosts.

```bash
sudo groupadd --gid 2000 engineers
sudo groupadd --gid 2001 epics
```

Add `rich` to `engineers`, then log out and back in so the new group takes effect before Step 5:

```bash
sudo usermod -aG engineers rich
```

### Step 4: Create the user accounts

Each person gets a private group with the same number as their UID, as Ubuntu does by default, but with the number set by hand.

An engineer (example `alice`), with sudo:

```bash
sudo groupadd --gid 2100 alice
sudo useradd --uid 2100 --gid alice --groups engineers,sudo \
    --create-home --shell /bin/bash alice
sudo passwd alice
```

An end user (example `bob`), with no extra groups:

```bash
sudo groupadd --gid 2200 bob
sudo useradd --uid 2200 --gid bob --create-home --shell /bin/bash bob
sudo passwd bob
```

The `epics` service account, with no login shell and no home directory:

```bash
sudo useradd --uid 2001 --gid epics \
    --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin epics
```

Check each account, and log out and back in after any change to your own groups:

```bash
id alice
id epics
getent group engineers
```

### Step 5: Create /opt/epics and set its permissions

Create the tree, give it to `root:engineers` and set the setgid bit so everything created inside it belongs to the `engineers` group:

```bash
sudo mkdir -p /opt/epics/{base,support,extensions,iocs}
sudo chown -R root:engineers /opt/epics
sudo chmod -R 2775 /opt/epics
```

Add default ACLs, as on the OSL training platform. New files and directories then get group write permission whatever each engineer's umask is, so one engineer can always update what another installed:

```bash
sudo setfacl -R -d -m u::rwx,g::rwx,o::rx /opt/epics
```

Check the result:

```bash
ls -ld /opt/epics /opt/epics/*
getfacl /opt/epics
```

Each directory should show `drwxrwsr-x+ root engineers` (the `s` is the setgid bit, the `+` means an ACL is set), and `getfacl` should list `default:group::rwx`.

Then, as an engineer and without sudo, check that you can write and that new files are group-writable:

```bash
mkdir /opt/epics/base/test
ls -ld /opt/epics/base/test
rmdir /opt/epics/base/test
```

From here on, engineers install base and support modules into their version directories (for example `/opt/epics/base/7.0.8`) as themselves, never with sudo. The autosave directory is added once its location is decided.

### Step 6: Create the EPICS login environment

Create `/etc/profile.d/epics.sh` with the variables from EPICS environment settings. Every user reads it at login, and it must be in place before engineers build EPICS base and the support modules. Set `EPICS_BASE_VERSION` to the base release that will be installed:

```bash
sudo tee /etc/profile.d/epics.sh > /dev/null <<'EOF'
# EPICS environment for every user, read at login through /etc/profile.
# Change EPICS_BASE_VERSION when a new base release is put into use.
EPICS_BASE_VERSION=7.0.8
export EPICS_BASE=/opt/epics/base/${EPICS_BASE_VERSION}
export EPICS_HOST_ARCH=linux-x86_64
export PATH=${EPICS_BASE}/bin/${EPICS_HOST_ARCH}:${PATH}

# Isolated LAN: clients find PVs by UDP broadcast (see Network configuration).
# EPICS_CA_ADDR_LIST and EPICS_PVA_ADDR_LIST are deliberately not set.
export EPICS_CA_AUTO_ADDR_LIST=YES
export EPICS_PVA_AUTO_ADDR_LIST=YES

# Once Phoebus is installed, add its launcher directory, for example:
# export PATH=/opt/epics/extensions/phoebus:${PATH}
EOF
sudo chmod 644 /etc/profile.d/epics.sh
```

`EPICS_HOST_ARCH` is set directly rather than worked out by a script in EPICS base, so the file works before base is built. Log out and back in, then check:

```bash
env | grep ^EPICS
```

The output should list `EPICS_BASE=/opt/epics/base/7.0.8`, `EPICS_HOST_ARCH=linux-x86_64` and the two `AUTO_ADDR_LIST` settings. The host is now ready for engineers to build EPICS base and the support modules.
