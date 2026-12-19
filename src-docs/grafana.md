# Grafana with the EPICS Archiver: Installation, Configuration and Verification

Dec 18, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 19 December 2026 | Initial draft. Commands tested from scratch on the test VM |

## Introduction

Grafana shows archived PVs as web dashboards that anyone on the facility LAN can open in a browser, with nothing to install. This report installs Grafana OSS 13.4 on the archiver host, runs it as a systemd service, and connects it to the EPICS Archiver Appliance through the archiver data source plugin. Engineers use it to plot the PVs over time and share the dashboards with each other.

- Purpose: a repeatable Grafana installation that the facility’s engineers can rebuild, upgrade and operate.
- Prerequisites: the archiver host from the EPICS Archiver Appliance tutorial (version 0.3), with the archiver running. For the checks in Appendix B, the OPC UA demo IOC must be running and its five PVs archived, as in that tutorial’s Appendix B.
- Reader: an engineer (a member of the `engineers` group). Steps that change the operating system use `sudo`.

Grafana is developed by Grafana Labs ([grafana.com/docs/grafana](https://grafana.com/docs/grafana/latest/)). The data source plugin, `sasaki77-archiverappliance-datasource`, is developed on GitHub ([sasaki77/archiverappliance-datasource](https://github.com/sasaki77/archiverappliance-datasource)).

In scope:

- Grafana from Grafana Labs’ package repository, held at version 13.4, running as the packaged service `grafana-server`.
- The archiver data source plugin, the data source and one demo dashboard, set up by files from the epics4nasa repository.
- Viewing dashboards without logging in, and named Editor accounts for the engineers who make dashboards.

Out of scope:

- Live display during a test (the plugin’s live-update feature), alerting, LDAP or single sign-on.
- Cyber security hardening, including HTTPS (TLS) or a reverse proxy in front of Grafana. Grafana serves plain HTTP, so it must stay on the air-gapped controls network and never be exposed to a wider network.
- Other data sources, and Grafana on a different host from the archiver.
- Backups of Grafana’s database, which holds the engineers’ own dashboards: this report names the file; how it is backed up is agreed with the site, like the archiver’s data.

## What gets installed

Grafana is an Ubuntu package from Grafana Labs’ own package repository, which apt keeps at version 13.4. The archiver data source plugin is a release archive from GitHub. Everything else is a handful of configuration files from the epics4nasa repository. Nothing is built from source, and no container runtime is needed.

| Component | Version | Location | Source |
| --- | --- | --- | --- |
| Grafana OSS | 13.4.0 (released 8 December 2026) | Program in `/usr/share/grafana`, service `grafana-server` | Package `grafana` from `https://apt.grafana.com` |
| Archiver data source plugin | 2.2.0 (released 22 October 2026) | `/var/lib/grafana/plugins/archiverappliance-datasource` | `archiverappliance-datasource.zip`, about 60 MB, from the [2.2.0 release on GitHub](https://github.com/sasaki77/archiverappliance-datasource/releases/tag/2.2.0) |
| Package repository and version pin |  | `/etc/apt/sources.list.d/grafana.list`, `/etc/apt/preferences.d/grafana`, key in `/etc/apt/keyrings/grafana.asc` | Folder `grafana/apt` in the epics4nasa repository; key from Grafana Labs |
| Service settings |  | `/etc/systemd/system/grafana-server.service.d/epics4nasa.conf` | Folder `grafana/grafana-server.service.d` in the repository |
| Data source and dashboard provisioning |  | `/etc/grafana/provisioning/datasources/epics-archiver.yaml`, `/etc/grafana/provisioning/dashboards/epics4nasa.yaml` | Folder `grafana/provisioning` in the repository |
| Demo dashboard |  | `/etc/grafana/dashboards/epics4nasa/opcua-demo.json` | Folder `grafana/dashboards` in the repository |
| Grafana’s database |  | `/var/lib/grafana/grafana.db` | Created by Grafana: accounts, preferences and the engineers’ own dashboards |

Version choices:

- Grafana Labs’ repository, not a release archive: Grafana is a web service that gets security fixes several times a year, and apt installs them like the host’s other packages. Ubuntu itself does not package Grafana.
- Held at 13.4: Grafana’s minor releases have broken this plugin before (plugin release 2.1.4 fixed a break caused by Grafana 13.1). The pin in `/etc/apt/preferences.d/grafana` lets apt install 13.4 point releases, which carry the security fixes, but not 13.5 or 14 until an engineer has checked the plugin with them and edited the pin (Upgrading).
- Plugin 2.2.0: the latest release. It needs Grafana 12.0 or later and was developed against Grafana 13.1. It is not signed by Grafana Labs and is not in Grafana’s plugin catalog, so Grafana loads it only because the service settings allow this one plugin by name.

The repository holds every file this report installs:

```text
grafana/
├── apt/
│   ├── grafana.list                     Grafana Labs' package repository
│   └── grafana.pref                     holds Grafana at 13.4
├── grafana-server.service.d/
│   └── epics4nasa.conf                  service settings (GF_* variables)
├── provisioning/
│   ├── datasources/epics-archiver.yaml  the EPICS Archiver data source
│   └── dashboards/epics4nasa.yaml       loads the dashboards folder
├── dashboards/
│   └── opcua-demo.json                  the demo dashboard
└── check-grafana.sh                     quick check (Appendix B, Step 6)
```

## How it works

Grafana runs on the archiver host as the service `grafana-server`, under its own `grafana` account. A browser on any workstation opens Grafana’s web pages on port 3000. When a dashboard needs data, Grafana’s plugin backend asks the archiver’s retrieval web app for it, on the same host, and Grafana sends the browser the result.

![Architecture: a web browser on a LAN workstation connects over HTTP port 3000 to grafana-server on the archiver host, which runs as user grafana and contains the EPICS Archiver data source plugin backend. The plugin connects over HTTP to localhost port 17668, the Archiver Appliance retrieval web app (archappl.target, user epics), which reads archived data in /var/lib/archappl. grafana-server reads its provisioning files in /etc/grafana at start and reads and writes grafana.db in /var/lib/grafana.](images/grafana-architecture.png)

*Grafana on the archiver host. Arrows point from client to server; each label gives the protocol and the server’s port.*

The browser never talks to the archiver. The data source’s address, `http://localhost:17668/retrieval`, is the retrieval web app’s own Tomcat, as seen from the archiver host, so only port 3000 needs to be open to the LAN. This is the same retrieval web app that the Phoebus Data Browser reads.

Grafana reads its provisioning files at start-up: the data source, and the folder of dashboards that are kept in git. Dashboards that engineers make in the web pages are kept in Grafana’s own database, `/var/lib/grafana/grafana.db`, with the user accounts.

## Configuration

Grafana’s own configuration file, `/etc/grafana/grafana.ini`, stays exactly as the package installs it. Grafana takes each setting `key` in section `[section]` of that file from an environment variable `GF_<SECTION>_<KEY>` instead, when the variable is set ([Configure Grafana](https://grafana.com/docs/grafana/latest/setup-grafana/configure-grafana/#override-configuration-with-environment-variables)). The service settings set those variables, so every change is in a file from the repository, and package upgrades never ask to merge `grafana.ini`.

Service settings, in the drop-in file `epics4nasa.conf` for the packaged unit:

| Variable | Value | Purpose |
| --- | --- | --- |
| `GF_PLUGINS_ALLOW_LOADING_UNSIGNED_PLUGINS` | `sasaki77-archiverappliance-datasource` | Load the unsigned archiver plugin; every other unsigned plugin is still refused |
| `GF_AUTH_ANONYMOUS_ENABLED` | `true` | View dashboards without logging in |
| `GF_AUTH_ANONYMOUS_ORG_NAME` | `Main Org.` | The organisation those visitors see, Grafana’s default one |
| `GF_AUTH_ANONYMOUS_ORG_ROLE` | `Viewer` | Visitors can open dashboards and change the time range, but not save, edit or use Explore |
| `GF_USERS_ALLOW_SIGN_UP` | `false` | Only the admin creates accounts (Grafana’s default, stated here) |
| `GF_SERVER_HTTP_PORT` | `3000` | Grafana’s default port, stated here |
| `GF_ANALYTICS_REPORTING_ENABLED` | `false` | No usage statistics to Grafana Labs |
| `GF_ANALYTICS_CHECK_FOR_UPDATES`, `GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES` | `false` | No checks for new versions: updates are done by hand (Keeping it up to date) |
| `GF_NEWS_NEWS_FEED_ENABLED` | `false` | No Grafana blog feed on the home page |
| `GF_PLUGINS_PREINSTALL_DISABLED` | `true` | No plugins downloaded or updated automatically at start-up |
| `GF_PLUGINS_PUBLIC_KEY_RETRIEVAL_DISABLED` | `true` | No download of Grafana Labs’ plugin-signing key; Grafana uses the key built into it |

The last five keep Grafana from calling out to the internet, which the facility LAN does not reach. The file holds no passwords:

`grafana/grafana-server.service.d/epics4nasa.conf`:

```text
# systemd drop-in for the packaged grafana-server.service: our Grafana
# settings, as GF_<SECTION>_<KEY> environment variables that override the
# same keys in /etc/grafana/grafana.ini. grafana.ini stays as the package
# ships it, so package upgrades never ask to merge it. No secrets here.
# Install with:
#   sudo install -d -m 755 /etc/systemd/system/grafana-server.service.d
#   sudo install -m 644 epics4nasa.conf /etc/systemd/system/grafana-server.service.d/
#   sudo systemctl daemon-reload
#   sudo systemctl restart grafana-server
# Check with: systemctl show grafana-server -p Environment
#
# No ordering on archappl.target: Grafana starts without the archiver, and
# its panels show an error until the archiver answers.

[Service]
# The EPICS Archiver Appliance data source plugin is not signed. Allow this
# one plugin by its id; any other unsigned plugin is still refused.
Environment=GF_PLUGINS_ALLOW_LOADING_UNSIGNED_PLUGINS=sasaki77-archiverappliance-datasource

# Anyone on the LAN may view dashboards without logging in, as a Viewer of
# the default organisation: they cannot save, edit or use Explore.
Environment=GF_AUTH_ANONYMOUS_ENABLED=true
Environment="GF_AUTH_ANONYMOUS_ORG_NAME=Main Org."
Environment=GF_AUTH_ANONYMOUS_ORG_ROLE=Viewer
# Only the admin creates accounts (the package default, stated here).
Environment=GF_USERS_ALLOW_SIGN_UP=false
# Plain HTTP on port 3000 (the package default, stated here).
Environment=GF_SERVER_HTTP_PORT=3000

# The facility LAN has no internet access: switch off everything that calls
# out to grafana.com or other sites.
# Usage statistics sent to Grafana Labs.
Environment=GF_ANALYTICS_REPORTING_ENABLED=false
# Checks for new Grafana and plugin versions. Updates are done by hand with
# apt and the tutorial's steps.
Environment=GF_ANALYTICS_CHECK_FOR_UPDATES=false
Environment=GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES=false
# The Grafana blog news feed on the home page.
Environment=GF_NEWS_NEWS_FEED_ENABLED=false
# Plugins downloaded and updated automatically at start-up. Our plugin is
# installed by hand at a fixed version; nothing else is wanted.
Environment=GF_PLUGINS_PREINSTALL_DISABLED=true
# Download of the key that checks signed plugins (every 10 days). Grafana
# falls back to the key built into it.
Environment=GF_PLUGINS_PUBLIC_KEY_RETRIEVAL_DISABLED=true
```

Grafana creates the data source from `epics-archiver.yaml` at every start ([Provision Grafana](https://grafana.com/docs/grafana/latest/administration/provisioning/#data-sources)). Its options, under `jsonData`, are the plugin’s own:

| Option | Value | Purpose |
| --- | --- | --- |
| `uid` | `epics-archiver` | A fixed id, so the dashboards in git can name this data source |
| `url` | `http://localhost:17668/retrieval` | The archiver’s retrieval web app, its `data_retrieval_url` on this host |
| `access` | `proxy` | Grafana fetches the data, not the browser |
| `isDefault` | `true` | New panels and Explore start with this data source |
| `editable` | `false` | Locked in the web pages: change the file instead |
| `useBackend` | `true` | Queries run in the plugin’s backend inside Grafana |
| `defaultOperator` | `raw` | Every archived sample, as the Phoebus Data Browser shows it. A query can ask for another operator, such as `mean` (averaged to the panel’s width, lighter for long runs), `max` or `last` |
| `hideInvalid` | `true` | Leave out samples that the archiver marks as invalid |

`grafana/provisioning/datasources/epics-archiver.yaml`:

```text
# Grafana data source for the EPICS Archiver Appliance, read at start-up
# from /etc/grafana/provisioning/datasources/. Edit this file, not the
# data source page in the web UI (editable: false locks it there), then
# restart grafana-server.
apiVersion: 1

datasources:
  - name: EPICS Archiver
    type: sasaki77-archiverappliance-datasource
    # Fixed id, used by the provisioned dashboards.
    uid: epics-archiver
    # The Grafana server fetches the data, not the browser, so localhost is
    # the archiver host itself: the retrieval web app's Tomcat.
    access: proxy
    url: http://localhost:17668/retrieval
    isDefault: true
    editable: false
    jsonData:
      # Queries run in the plugin's backend inside Grafana.
      useBackend: true
      # Every sample, not averaged to the panel width. Panels can set
      # another operator per query (mean, max, last, ...).
      defaultOperator: raw
      # Leave out samples the archiver marks invalid.
      hideInvalid: true
```

The dashboard provider loads every dashboard file in `/etc/grafana/dashboards/epics4nasa` into the Grafana folder `epics4nasa`. Those dashboards are kept in git: the web pages cannot save changes to them or delete them. Engineers make their own copy instead (Appendix B, Step 5).

`grafana/provisioning/dashboards/epics4nasa.yaml`:

```text
# Grafana dashboard provider, read at start-up from
# /etc/grafana/provisioning/dashboards/. Loads every dashboard JSON file in
# /etc/grafana/dashboards/epics4nasa/ into the Grafana folder "epics4nasa".
apiVersion: 1

providers:
  - name: epics4nasa
    type: file
    folder: epics4nasa
    # The files are the master copy: the web UI cannot save changes to these
    # dashboards or delete them. Make your own copy with "Save as copy".
    allowUiUpdates: false
    disableDeletion: true
    options:
      path: /etc/grafana/dashboards/epics4nasa
```

The demo dashboard, “OPC UA demo” (`opcua-demo.json`, id `opcua-demo`), shows the five PVs of the OPC UA demo IOC over the last hour:

| Panel | Type | PVs | Operator |
| --- | --- | --- | --- |
| Temperature and setpoint | Time series, in degC | `DEMO:Temperature`, `DEMO:Setpoint` (dashed) | `raw` |
| Heater and controller status | State timeline, with the states’ names | `DEMO:HeaterOn`, `DEMO:Status` | `raw` |
| Heartbeat | Single value | `DEMO:Heartbeat` | `last` |

To change a dashboard that is kept in git, edit its JSON file in the repository (or make a copy in the web pages, change it, and use Export, then Export as JSON), install the file again and wait about 10 seconds: Grafana rereads the folder by itself.

## Service deployment

The package installs the unit `grafana-server.service`, which runs Grafana as the `grafana` account and restarts it if it fails. The package neither enables nor starts it: Appendix A does, after the configuration is in place. The drop-in file `epics4nasa.conf` adds only the environment variables; systemd reads it with the unit ([systemd.unit](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html)).

| Unit setting | Value | Why |
| --- | --- | --- |
| `User`, `Group` | `grafana` | Grafana’s own service account, created by the package. It can read `/etc/grafana` and write only `/var/lib/grafana` and `/var/log/grafana` |
| `ExecStart` | `/usr/share/grafana/bin/grafana server ...` | Runs Grafana in the foreground with the package’s paths |
| `Restart` | `on-failure` | Restart after a crash |
| `After` | `network-online.target` and database services | Start once the network is up. The unit has no order on the archiver: Grafana starts without it, and its panels show an error until the archiver answers |
| `ProtectSystem`, `ProtectHome`, `PrivateTmp`, `NoNewPrivileges` and others | set | A sandbox: Grafana cannot change the system, see home directories or gain privileges |
| `Environment` (drop-in) | See Configuration | Our settings |

Everyday commands:

| Task | Command |
| --- | --- |
| Status and last log lines | `systemctl status grafana-server` |
| Follow the log | `journalctl -u grafana-server -f` |
| Log since the host started | `journalctl -u grafana-server -b` |
| Stop, start, restart | `sudo systemctl stop grafana-server`, `sudo systemctl start grafana-server`, `sudo systemctl restart grafana-server` |
| Start at boot, or not | `sudo systemctl enable grafana-server`, `sudo systemctl disable grafana-server` |
| Show the settings from the drop-in | `systemctl show grafana-server -p Environment` |
| After editing the drop-in | `sudo systemctl daemon-reload`, then restart |
| Is Grafana answering? | `curl -s http://localhost:3000/api/health`, which prints `"database": "ok"` |

Grafana starts in a few seconds. Its log lines are long and start with `logger=`. At every stop the log shows `level=error` lines `plugin process exited` with `signal: terminated`, one per plugin: Grafana stopping its plugins, which is harmless.

## Accounts and access

Anyone who can reach port 3000 can open the dashboards without logging in, as a Viewer: they can pick a dashboard, change its time range and look at values, but cannot save, edit, delete or use Explore. Grafana sends them to the home page if they open Explore. They can read the data source’s settings, which hold no secrets, because their dashboards need them.

To plot a PV that is on no dashboard, or to make a dashboard, an engineer logs in with a named account that has the Editor role. Editors use Explore (pick a PV and plot it) and save dashboards of their own, usually starting from a copy of the demo dashboard. The admin creates these accounts in the web pages (Appendix B, Step 5); there is no sign-up page. Prefer one account per engineer to sharing the admin account: Grafana then records who changed what.

The admin account, `admin`, is for managing accounts and Grafana’s own settings. Its password is set at installation by the engineer who installs Grafana (Appendix A, Step 5), and is kept like other host passwords: never in a file or the repository.

Grafana serves plain HTTP, so passwords cross the LAN unencrypted when engineers log in. This matches the rest of the facility’s tools today; HTTPS can be added later with a certificate from the site.

## Keeping it up to date

apt updates Grafana, but only when an engineer asks it to: Ubuntu’s unattended upgrades install security updates from Ubuntu’s own repositories, not from Grafana Labs’ repository. The plugin is only updated by hand.

| Component | Updated by | What engineers do |
| --- | --- | --- |
| Grafana 13.4 point releases | apt, by hand | About once a month, or when Grafana Labs announces a security fix: `sudo apt update && sudo apt upgrade`. The package restarts `grafana-server` itself (`RESTART_ON_UPGRADE=true` in `/etc/default/grafana-server`). Then open the demo dashboard and check that it shows data |
| Grafana 13.5, 14 and later | Nobody: the pin holds Grafana at 13.4 | Check the plugin with the new version first, then move the pin (Upgrading) |
| Archiver data source plugin | Nobody | Check the [plugin’s releases](https://github.com/sasaki77/archiverappliance-datasource/releases) at the same time, and upgrade as in Upgrading |
| Grafana Labs’ signing key | Nobody | The key in `/etc/apt/keyrings/grafana.asc` expires on 22 August 2027. Before then, download it again as in Appendix A, Step 1; Grafana Labs extends it. Until then `apt update` reports an error for `apt.grafana.com` |

The monthly routine, about ten minutes:

1. Read Grafana Labs’ [security advisories](https://grafana.com/security/security-advisories/) and the plugin’s releases page.
2. Run `sudo apt update && sudo apt upgrade` and note whether `grafana` was upgraded.
3. Open the demo dashboard and check that all three panels show data.

The engineers’ own dashboards are only in `/var/lib/grafana/grafana.db`. Back up that file with the archiver’s data, and stop Grafana while copying it, so that the copy is consistent.

## Upgrading

Upgrade Grafana to a new minor or major version on a test host first, and only when the plugin supports it.

- Grafana: read the plugin’s release notes and its `plugin.json` (`grafanaDependency`) for the new version, and Grafana’s [release notes and breaking changes](https://grafana.com/docs/grafana/latest/whatsnew/). On the test host, edit `Pin: version 13.4.*` in the repository’s `grafana.pref` to the new version, such as `13.5.*`, install it as in Appendix A, Step 1, and run `sudo apt update && sudo apt upgrade`. Check as in Appendix B. If it works, do the same on the archiver host and commit the pin.
- Going back: `sudo apt install grafana=13.4.0` with the old pin restored. Grafana’s database may have been changed by the newer version; restore `grafana.db` from the backup if Grafana then refuses to start.
- Plugin: download the new release as in Appendix A, Step 3, into a new folder, and check its checksum against the one the GitHub release page shows for the file. Stop Grafana, move `/var/lib/grafana/plugins/archiverappliance-datasource` aside to a folder outside `/var/lib/grafana/plugins`, unpack the new one, start Grafana and check as in Appendix B. Delete the old folder when the new release works.

## Troubleshooting

Start with the log: `journalctl -u grafana-server -b`. A panel with a problem shows a red warning triangle in its top-left corner; click it to read the error, and Inspect, then Error, for all of it.

| Symptom | Likely cause | Check |
| --- | --- | --- |
| Every panel shows “No data” and a red triangle. The error starts `url = "http://localhost:17668/retrieval/data/getData.raw?...` and ends `connect: connection refused` | The archiver is stopped | `systemctl status 'archappl@*'`. Once it runs, reload the page: Grafana needs no restart |
| The same, about 40 seconds after a start of the host or of the archiver | The archiver is still starting | Wait for `All components in this appliance have started up` in `journalctl -u archappl@mgmt`, then reload |
| One PV shows no data, and its error ends `required=200, received=404` | The PV is not archived, or its name is misspelt | `curl -s "http://localhost:17665/mgmt/bpl/getPVStatus?pv=<PV>" \| jq` |
| “No data” with no red triangle | The PV has no samples in the time range | Widen the time range, or check the PV’s `lastEvent` with `getPVStatus` |
| A line runs flat through a period when the archiver was stopped | Panels join the last sample before a gap to the first after it | Nothing is stored for that period: `getPVStatus` and the archiver’s log show when it stopped. A flat line alone does not prove the archiver was recording |
| The data source page’s Save & test says it works, but panels show errors | This plugin’s test always reports success (“This is a fake success message”) | Check with the demo dashboard or Explore, never with Save & test |
| The data source is missing, and the log shows `plugin is unsigned` but no `Permitting unsigned plugin` | The drop-in is not in effect | `systemctl show grafana-server -p Environment`; `sudo systemctl daemon-reload` and restart |
| The data source is missing, and the log does not mention the plugin | The plugin is not unpacked where Grafana looks | `ls /var/lib/grafana/plugins/archiverappliance-datasource/dist/plugin.json` (Appendix A, Step 3) |
| Grafana stops at once, and the log mentions `bind` or `address already in use` | Another program uses port 3000 | `sudo ss -ltnp 'sport = :3000'` |
| Saving the demo dashboard shows “This dashboard cannot be saved from the Grafana UI because it has been provisioned from another source” | Expected: it is kept in git | Save as copy (Appendix B, Step 5), or change the JSON file in the repository |
| The admin password is lost |  | Set a new one as in Appendix A, Step 5; Grafana may keep running |
| After an apt upgrade, panels fail or the log shows plugin errors | The new Grafana version breaks the plugin | Go back to the old version (Upgrading) and report it to the plugin’s [issue tracker](https://github.com/sasaki77/archiverappliance-datasource/issues) |
| `apt update` reports `EXPKEYSIG` or `NO_PUBKEY` for `apt.grafana.com` | Grafana Labs’ signing key has expired or changed | Download the key again (Appendix A, Step 1) |

## Appendix A: Installation tutorial

Step by step, the commands that install Grafana on the archiver host. Run them in the order given, as an engineer (a member of the `engineers` group), in one terminal.

The configuration files come ready-made from the folder `grafana` of the epics4nasa repository. The commands expect a copy of the repository in your home directory, `~/epics4nasa`, as in the archiver tutorial.

### Step 1: Add Grafana Labs’ package repository

Download Grafana Labs’ signing key, then install the repository’s address and the version pin from the epics4nasa repository:

```text
sudo curl -fsSL -o /etc/apt/keyrings/grafana.asc https://apt.grafana.com/gpg-full.key
gpg --show-keys /etc/apt/keyrings/grafana.asc
```

`gpg` should list, among older and revoked keys, a key `B53AE77BADB630A683046005963FA27710458545` for `Grafana Labs <engineering@grafana.com>` that `expires: 2027-08-22`: the key that signs the packages today.

```text
cd ~/epics4nasa/grafana
sudo install -m 644 apt/grafana.list /etc/apt/sources.list.d/grafana.list
sudo install -m 644 apt/grafana.pref /etc/apt/preferences.d/grafana
sudo apt update
apt-cache policy grafana
```

The two files are:

`grafana/apt/grafana.list`:

```text
# Grafana Labs' package repository: Grafana OSS (package grafana).
# Signed by the key in /etc/apt/keyrings/grafana.asc, from
# https://apt.grafana.com/gpg-full.key. apt/grafana.pref pins the version.
deb [signed-by=/etc/apt/keyrings/grafana.asc] https://apt.grafana.com stable main
```

`grafana/apt/grafana.pref`:

```text
# Keep Grafana on minor version 13.4: point releases (security fixes)
# still install with apt, but a move to 13.5 or 14 needs this pin edited
# after the archiver data source plugin has been checked against it.
Package: grafana
Pin: version 13.4.*
Pin-Priority: 900
```

`apt-cache policy` should show `Candidate: 13.4.0`, and `13.4.0 900` in the version table: the pin’s priority, 900, puts 13.4 above every other version, which have 500.

### Step 2: Install Grafana

```text
sudo apt install -y grafana
dpkg-query -W grafana
```

`dpkg-query` should print `grafana` and `13.4.0`. The installation ends with a note that Grafana is not started; Step 6 starts it once the configuration is in place. The package creates the `grafana` account, `/etc/grafana` (owned by root, readable by the `grafana` group), `/var/lib/grafana` and `/var/log/grafana`.

### Step 3: Install the archiver data source plugin

Download the plugin release, about 60 MB, into `~/downloads/grafana-plugins`:

```text
sudo apt install -y unzip
mkdir -p ~/downloads/grafana-plugins
cd ~/downloads/grafana-plugins
curl -L -O https://github.com/sasaki77/archiverappliance-datasource/releases/download/2.2.0/archiverappliance-datasource.zip
sha256sum archiverappliance-datasource.zip
```

`sha256sum` should print `7224da0184c6522c2049316db8892bad0d4b45f545faadf8ed4d953172200085`, the checksum that the release page on GitHub shows for the file. Unpack it into Grafana’s plugin folder:

```text
sudo unzip -q archiverappliance-datasource.zip -d /var/lib/grafana/plugins
ls /var/lib/grafana/plugins/archiverappliance-datasource/dist
```

`ls` should list, among others, `plugin.json`, `module.js` and `gpx_archiver-datasource-backend_linux_amd64`, the plugin’s backend program. The archive also holds the plugin’s source code; Grafana finds the plugin itself in `dist`.

Grafana’s own command `grafana cli plugins install` can also install a plugin, but it downloads the file itself and cannot check its checksum, so this report unpacks the checked file instead.

### Step 4: Install the configuration

```text
cd ~/epics4nasa/grafana
sudo install -d -m 755 /etc/systemd/system/grafana-server.service.d
sudo install -m 644 grafana-server.service.d/epics4nasa.conf /etc/systemd/system/grafana-server.service.d/
sudo install -o root -g grafana -m 640 provisioning/datasources/epics-archiver.yaml /etc/grafana/provisioning/datasources/
sudo install -o root -g grafana -m 640 provisioning/dashboards/epics4nasa.yaml /etc/grafana/provisioning/dashboards/
sudo install -d -o root -g grafana -m 755 /etc/grafana/dashboards/epics4nasa
sudo install -o root -g grafana -m 640 dashboards/opcua-demo.json /etc/grafana/dashboards/epics4nasa/
sudo systemctl daemon-reload
systemctl show grafana-server -p Environment
```

The files are shown in Configuration. `systemctl show` should print one long line that starts `Environment=PLUGIN_UNIX_SOCKET_DIR=/run/grafana` and holds the variables from the drop-in file. The package’s own `sample.yaml` files in the provisioning folders stay: they define nothing.

### Step 5: Set the admin password

Choose the admin password and type it at the prompt; it does not appear on screen, in the shell history or in any file:

```text
cd /
read -rsp 'New Grafana admin password: ' GRAFANA_ADMIN_PASSWORD; echo
printf '%s\n' "$GRAFANA_ADMIN_PASSWORD" | sudo -u grafana grafana cli admin reset-admin-password --password-from-stdin
unset GRAFANA_ADMIN_PASSWORD
```

Among many log lines, `grafana cli` should print `Admin password changed successfully ✔`. Run it as the `grafana` account, as shown: on a new installation it also creates Grafana’s database, `/var/lib/grafana/grafana.db`, which must belong to `grafana`. Run it from `/`, as the first line does: in your home folder, which the `grafana` account cannot read, `grafana cli` stops with `panic: error getting work directory: stat .: permission denied`. Setting the password before Grafana first starts means the default password, `admin`, is never in use.

### Step 6: Start Grafana

```text
sudo systemctl enable --now grafana-server
systemctl status grafana-server
journalctl -u grafana-server -b | grep 'unsigned'
```

`systemctl status` should show `active (running)`. The log should show two lines for the plugin, a warning `Plugin is unsigned` and then `Permitting unsigned plugin. This is not recommended`, with `pluginId=sasaki77-archiverappliance-datasource`: Grafana loads it because the drop-in allows it. Then:

```text
curl -s http://localhost:3000/api/health | jq
```

`curl` should print JSON with `"database": "ok"` and `"version": "13.4.0"`.

### Step 7: Check the web pages

Open Grafana in a web browser on the host, without logging in:

```text
http://localhost:3000
```

From another host on the LAN, use this host’s name in place of `localhost`. The home page should open without asking for a password, with Sign in at the top right. Open the menu (top left), Dashboards: there should be a folder `epics4nasa` with the dashboard “OPC UA demo”. Appendix B checks it with data.

## Appendix B: Verification with the demo IOC

These checks open the demo dashboard and Explore with the PVs of the OPC UA demo IOC, and check who may change what. They need Grafana running (Appendix A), the archiver running, and the demo IOC running with its five PVs archived, as in the archiver tutorial’s Appendix B. Run the commands as an engineer on the archiver host, and use a web browser on a workstation on the LAN.

### Step 1: Check that the demo PVs are archived

```text
caget DEMO:Temperature DEMO:Setpoint DEMO:HeaterOn DEMO:Status DEMO:Heartbeat
curl -s "http://localhost:17665/mgmt/bpl/getPVStatus?pv=DEMO:Temperature,DEMO:Setpoint,DEMO:HeaterOn,DEMO:Status,DEMO:Heartbeat" | jq '.[] | {pvName, status}'
```

`caget` should show a value for each PV, and `curl` should show `"status": "Being archived"` for all five. If not, follow the archiver tutorial’s Appendix B, Steps 1 to 3, first.

### Step 2: Open the demo dashboard from a workstation

In a browser on a workstation, without logging in, open:

```text
http://<archiver host>:3000/d/opcua-demo
```

The dashboard should show three panels with data and no red triangles: the temperature and setpoint, the heater and controller states, and the heartbeat count. Click the time range at the top (Last 1 hour) and choose Last 15 minutes: the panels should redraw for the new range.

![The OPC UA demo dashboard over the last 5 minutes, opened without logging in: the temperature rises from 20 to the 40 degC setpoint (dashed), DEMO:HeaterOn changes from Off to On, DEMO:Status from Off to Heating and then At setpoint, and the Heartbeat panel shows 347. There is a Sign in link at the top right and no Edit button.](images/grafana-demo-dashboard.png)

*The demo dashboard, opened without logging in, after the process change of Step 3 (time range Last 5 minutes).*

### Step 3: Make the demo process change and watch it

Click the arrow next to the refresh button, at the top right, and choose 10s: the dashboard then reloads every 10 seconds. On the archiver host, turn the heater on with a setpoint of 40 degC:

```text
caput DEMO:Setpoint 40
caput DEMO:HeaterOn 1
```

Within about 20 seconds the dashboard should show the setpoint step to 40, `DEMO:HeaterOn` change to On, `DEMO:Status` to Heating and then At setpoint, and the temperature rise to 40. The data comes from the archiver, which writes its samples to disk about every 10 seconds, so the newest few seconds can be missing. Turn the heater off again:

```text
caput DEMO:HeaterOn 0
```

### Step 4: Check that visitors cannot change anything

Still without logging in:

- The dashboard should have no Edit button at the top right.
- Open `http://<archiver host>:3000/explore`: Grafana should show its home page instead.

On the archiver host, ask Grafana what a visitor may do with the demo dashboard, without logging in:

```text
curl -s http://localhost:3000/api/dashboards/uid/opcua-demo | jq '.meta | {canEdit, canSave}'
```

`curl` should print `"canEdit": false` and `"canSave": false`: visitors have the Viewer role. If either is `true`, check `GF_AUTH_ANONYMOUS_ORG_ROLE` in the drop-in file.

### Step 5: Create an Editor account, plot a PV in Explore and copy the dashboard

Click Sign in and log in as `admin`. Open the menu, Administration, Users and access, Users, and click New user. Enter a name, a user name and a password for an engineer, and click Create user. On the user’s page, under Organizations, click Change role for Main Org., choose Editor and click Save.

Sign out (the profile picture at the top right, Sign out), and log in with the new account. Then:

1. Open the menu, Explore. The data source at the top should be EPICS Archiver.
2. Click the PV field and type `DEMO:Temperature`; Grafana suggests matching PV names from the archiver. Choose it, then click Run query: the blue button with two circling arrows at the top right. A plot of the temperature over the last hour should appear.
3. Open the demo dashboard and click Edit, then Save. Grafana should refuse: “This dashboard cannot be saved from the Grafana UI because it has been provisioned from another source.” Click Cancel, then Exit edit.
4. Click Edit again, then the arrow next to Save, and choose Save as copy. Keep the title “OPC UA demo Copy”, change Folder from `epics4nasa` to Dashboards (the top level), and click Save. Grafana shows “Dashboard saved” and opens the copy, which is yours to change and save.

Engineers make their own dashboards this way. Delete the copy when you are done: in the copy, click Edit, then Options (the gear icon at the right), View all settings and Delete dashboard; type `Delete` and click Delete. Grafana keeps deleted dashboards for 12 months under Dashboards, Recently deleted.

### Step 6: Run the quick check (optional)

The script `check-grafana.sh` in the repository repeats the main checks from the command line: the service, the health endpoint, what visitors may do, the demo dashboard, the plugin, a real query through the data source for each PV named, and that `grafana.ini` is unchanged. The queries need the admin password, typed at a prompt:

```text
read -rsp 'Grafana admin password: ' GRAFANA_ADMIN_PASSWORD; echo; export GRAFANA_ADMIN_PASSWORD
bash ~/epics4nasa/grafana/check-grafana.sh DEMO:Heartbeat DEMO:Temperature
unset GRAFANA_ADMIN_PASSWORD
```

Each line should start with `PASS`, and the script should end with `All checks passed.` The script is a quick check for later, after an upgrade for example; it does not replace Steps 2 to 5.

### Step 7: Check that Grafana comes back after a restart

```text
sudo systemctl restart grafana-server
```

Reload the demo dashboard: it should show data again within a few seconds. Then restart the host with `sudo reboot`. Once it is back and the archiver has started (about 40 seconds after Grafana), the demo dashboard should show data with no further step: `systemctl is-enabled grafana-server archappl.target` prints `enabled` twice.

## Sources

Grafana 13.4:

- [Install Grafana on Debian or Ubuntu](https://grafana.com/docs/grafana/latest/setup-grafana/installation/debian/): the apt repository, key and package
- [Configure Grafana](https://grafana.com/docs/grafana/latest/setup-grafana/configure-grafana/): `GF_*` environment variables, `[analytics]`, `[news]`, `[plugins]`, `[auth.anonymous]`, `[users]`; the defaults read from `/usr/share/grafana/conf/defaults.ini` of the 13.4.0 package
- [Provision Grafana](https://grafana.com/docs/grafana/latest/administration/provisioning/): data source and dashboard provider files
- [Anonymous authentication](https://grafana.com/docs/grafana/latest/setup-grafana/configure-access/configure-authentication/anonymous-auth/) and [roles and permissions](https://grafana.com/docs/grafana/latest/administration/roles-and-permissions/)
- [Plugin management](https://grafana.com/docs/grafana/latest/administration/plugin-management/): plugin signatures and allowing unsigned plugins
- [Grafana CLI](https://grafana.com/docs/grafana/latest/cli/): `admin reset-admin-password --password-from-stdin`
- [Security advisories](https://grafana.com/security/security-advisories/)
- The 13.4.0 package itself: its unit `grafana-server.service`, `/etc/default/grafana-server` and its install scripts, read on the test workstation

Archiver data source plugin 2.2.0:

- [Release 2.2.0](https://github.com/sasaki77/archiverappliance-datasource/releases/tag/2.2.0): the release file and its checksum
- [Documentation](https://sasaki77.github.io/archiverappliance-datasource/) and the source at the `2.2.0` tag: `src/types.ts` (data source options and query fields), `pkg/datasource.go` (the health check that always reports success), `plugin.json` (Grafana 12.0 or later)

Other:

- [systemd.unit](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html): drop-in files; [apt\_preferences](https://manpages.ubuntu.com/manpages/noble/man5/apt_preferences.5.html): version pins and priorities
- OSL’s EPICS training platform (Grafana with this plugin in Docker Compose), whose data source settings this report keeps

Related OSL reports: EPICS Host Configuration Design, OPC UA Demo IOC, EPICS Archiver Appliance: Installation, Configuration and Verification, Phoebus Installation and First Screen.
