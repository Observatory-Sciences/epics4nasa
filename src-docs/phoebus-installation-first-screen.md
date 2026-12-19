# Phoebus Installation and First Screen

Dec 17, 2026 · @Ulrik Pedersen

| Revision | Date | Description |
| --- | --- | --- |
| 0.1 | 17 December 2026 | Initial tutorial for discussion. Commands tested on an Ubuntu 24.04 desktop |
| 0.2 | 19 December 2026 | Site settings file from the epics4nasa repository, with the Data Browser’s archiver settings and a workaround for an Archiver Appliance 2.5.0 fault |

## Introduction

Phoebus is the EPICS operator interface: one Java desktop program that shows PVs on operator screens and holds tools such as PV tables, plots of PV history and the alarm display. Its Display Builder application both edits screens and runs them. This report shows how to install Phoebus on a host, configure it for the isolated EPICS LAN, start it, and build a first screen with Display Builder that shows the PVs of the OPC UA demo IOC.

- Purpose: a repeatable Phoebus installation, the same on every host, and a first hands-on look at Display Builder for engineers who will build the facility’s operator screens.
- Prerequisites: a host prepared with the EPICS Host Configuration Design, Appendix A (which installs the Java 21 runtime and `/etc/profile.d/epics.sh`), and the demo IOC from the OPC UA Demo IOC tutorial, built and running with its OPC UA server simulation or real PLC.
- Reader: an engineer (a member of the `engineers` group). End users only start Phoebus and open screens.

Phoebus is developed by the EPICS community on GitHub ([ControlSystemStudio/phoebus](https://github.com/ControlSystemStudio/phoebus)), and its user manual is at [control-system-studio.readthedocs.io](https://control-system-studio.readthedocs.io/).

## Scope

This tutorial covers the first hour with Phoebus: install it once per host, start it, and make one screen that reads and writes live PVs.

In scope:

- Installing the Phoebus release archive into `/opt/epics/extensions/phoebus`.
- One site settings file that sets the Channel Access and PV Access search for the isolated LAN.
- Putting Phoebus on every user’s `PATH` and in the desktop applications menu, and starting it.
- Checking that Phoebus reaches PVs on the network.
- Creating, editing and running a first Display Builder screen for the demo IOC (Appendix B).

Out of scope:

- The Phoebus services: alarm server, archiver, save and restore, logbook (Olog) and channel finder.
- Building Phoebus from source or making a site-specific Phoebus product.
- Where finished operator screens are deployed for end users, and how end users open them (still to be agreed).

## What gets installed

Phoebus 6.0.0 is installed from its Linux release archive and runs on the Java 21 runtime that the host setup already installs. Phoebus is not built here.

| Component | Version | Location | Source |
| --- | --- | --- | --- |
| Phoebus | 6.0.0 (released 9 October 2026) | `/opt/epics/extensions/phoebus` | `phoebus-linux-6.0.0.tar.gz`, about 325 MB, from the [v6.0.0 release on GitHub](https://github.com/ControlSystemStudio/phoebus/releases/tag/v6.0.0) |
| Java runtime | 21 | `/usr/bin/java` | OS package `openjdk-21-jre`, installed in Appendix A, Step 2 of the host configuration design |
| Site settings |  | `/opt/epics/extensions/phoebus/settings.ini` | Copied from the epics4nasa repository by an engineer (Appendix A, Step 3) |
| Desktop menu entry |  | `/usr/share/applications/phoebus.desktop` | Written by an engineer with sudo (Appendix A, Step 6) |
| Per-user state |  | `~/.phoebus` in each user’s home directory | Created by Phoebus the first time a user starts it |

What the installation contains:

- `phoebus.sh`: the launcher script that users run.
- `product-6.0.0.jar` and `lib/`: the program and the libraries it uses, including JavaFX, the graphics library Phoebus draws its windows with.
- `doc/`: the user manual, also shown inside Phoebus under Help.

Layout and working practice:

- Phoebus is an extension, so it follows the host configuration design: one directory, `/opt/epics/extensions/phoebus`, not one directory per version.
- An upgrade unpacks the new release beside the old one, copies `settings.ini` into it, and then swaps the two directory names. Nothing in a user’s `~/.phoebus` needs to change.
- Engineers install Phoebus as themselves, never with `sudo`. End users can read and run it but not change it.
- `~/.phoebus` holds each user’s window layout and recently opened files. Deleting it resets Phoebus to its starting layout for that user.

## Configuration

Phoebus is configured with preference settings, and one site file, `settings.ini` next to the program, sets them the same for every user of the host. Phoebus reads that file by itself at start-up, so the launcher needs no options.

Where settings come from, each overriding the one before:

| Source | Where | Used for |
| --- | --- | --- |
| Built-in defaults | Inside Phoebus | Everything not set elsewhere. The full list, with a comment on each setting, is in the manual’s [Preferences Listing](https://control-system-studio.readthedocs.io/en/latest/preference_properties.html) |
| Site settings | `/opt/epics/extensions/phoebus/settings.ini` | Settings every user of this host shares, such as the EPICS network settings |

A settings file given with `phoebus.sh -settings <file>` overrides both for that session (see Command-line options).

Each line of `settings.ini` has the form `<package>/<setting>=<value>`, for example `org.phoebus.pv.ca/auto_addr_list=true`; lines starting with `#` are comments. Phoebus keeps settings for the session only: a preference changed inside Phoebus is gone after a restart, so lasting changes go in `settings.ini`.

The site file, `phoebus/settings.ini` in the epics4nasa repository, holds these settings:

| Setting | Value | Why |
| --- | --- | --- |
| `org.phoebus.pv.ca/addr_list` | empty | Channel Access searches by broadcast, as in the host design’s Network configuration |
| `org.phoebus.pv.ca/auto_addr_list` | `true` | Broadcast on every network interface |
| `org.phoebus.pv.pva/epics_pva_addr_list` | empty | The same for PV Access |
| `org.phoebus.pv.pva/epics_pva_auto_addr_list` | `YES` | The same for PV Access |
| `org.phoebus.pv/default` | `ca` | A PV name with no prefix, such as `DEMO:Setpoint`, uses Channel Access. `pva://DEMO:Setpoint` uses PV Access |
| `org.csstudio.trends.databrowser3/urls` | `pbraw://localhost:17668/retrieval`, named `Archiver` | The archives the Data Browser offers when searching for PVs: the EPICS Archiver Appliance (EPICS Archiver Appliance tutorial). On other hosts, `localhost` becomes the archiver host’s name |
| `org.csstudio.trends.databrowser3/archives` | The same | The archives a PV newly added to the Data Browser reads from |
| `org.phoebus.archive.reader.appliance/ppOptimizedWithLastSample` | `false` | Works around a fault in Archiver Appliance 2.5.0, which fails with `/ by zero` on plots shorter than 1.6 hours ([issue #566](https://github.com/archiver-appliance/epicsarchiverap/issues/566)). Remove it once an archiver release includes the fix |

The network settings match the built-in defaults and `/etc/profile.d/epics.sh`, but they are written out so the network settings are visible in one place. Phoebus does not read the `EPICS_CA_*` variables from `epics.sh`, so if the network changes, both files must change.

Other settings sites usually add later, once there are deployed screens:

- `org.phoebus.ui/home_display`: the screen the Home button opens.
- `org.phoebus.ui/top_resources`: screens listed in the File menu and on the toolbar.

The launcher starts Phoebus in server mode on TCP port 4918: starting Phoebus again opens the new window or file in the copy already running. Two people logged in to the same host at the same time would share that port; whether this matters at the facility is still to be checked.

## Command-line options

`phoebus.sh` passes its options on to Phoebus. `phoebus.sh -help` prints them all, with examples. These are the ones engineers use most:

| Option | What it does |
| --- | --- |
| `-resource <file or URI>` | Opens a file, a web link or a list of PVs in the application that handles it: a `.bob` file in the Display Builder runtime, a `.plt` file in the Data Browser |
| `-settings <file>` | Loads a settings file at start-up, on top of the site file, to try out other settings without changing the site file. Each setting in the file replaces the site value; settings the file leaves out keep their site values |
| `-layout <file>` | Starts with a saved window layout instead of the one the user last had |
| `-clean` | Starts with an empty window, ignoring the saved layout, `-resource` and `-layout` |
| `-nosplash` | Starts without the splash screen |
| `-list` | Lists the applications by name, such as `display_runtime`, `probe` and `pv_table`, for the `app=` option below |

When Phoebus is already running, a new `phoebus.sh` hands its `-resource` to the running copy and exits (server mode, see Configuration). Options that only apply at start-up, such as `-settings` and `-layout`, then have no effect.

### Opening a screen

A plain path opens a screen with no options:

```text
phoebus.sh -resource ~/opcua-demo-ioc/opi/opcuaDemo.bob
```

- **Full path only.** A running Phoebus resolves a relative path against its own start folder (usually the home directory), not yours, and fails with `Cannot load model`. `~` is fine.
- **Remember: options need a URI:** `file:` + full path + `?` + options joined with `&`. `file:/path` and `file:///path` are the same.
- **Web servers:** `http://` and `https://` take the same options.
- **Remember: use double quotes** around a URI, or the shell cuts it at the first `&`. Inside them, write `$HOME` instead of `~`.

```text
# file: URI with a macro, opened in its own window
phoebus.sh -resource "file://$HOME/opcua-demo-ioc/opi/opcuaDemo.bob?P=DEMO:&target=window"
# the same screen from a web server
phoebus.sh -resource "http://<server>/opi/opcuaDemo.bob?P=DEMO:"
```

### Macros on the command line

A screen whose PV names are written `$(P)Temperature`, `$(P)Setpoint` and so on serves any heater that has those PVs. The macro value goes into the URI as an option. If the demo screen were written that way, this would open it for the demo IOC:

```text
phoebus.sh -resource "file://$HOME/opcua-demo-ioc/opi/opcuaDemo.bob?P=DEMO:"
```

Several macros are separated with `&`, for example `?P=DEMO:&R=Heater1:`. A `+` in a value stands for a space. A macro that is not given stays as written: the screen shows `$(P)` and its widgets cannot connect. A wrong value is just as visible: with `P=NOSUCH:`, every widget shows a disconnected border and a PV name such as `<NOSUCH:Temperature>`.

If the same screen with the same macros is already open, Phoebus brings it to the front instead of opening it again. The same screen with other macros opens in a new tab.

### Where it opens, and other applications

More options go after the macros, with `&`:

- `target=window` opens the screen in a new window instead of a tab of the main window. `target=window@800x600+200+150` also asks for a size and position, but the desktop may ignore them: GNOME on Ubuntu 24.04 kept its own window size.
- `app=<name>` picks the application, by the names `-list` prints. PVs are given with `pv://` and a `?` before the first PV name:

```text
phoebus.sh -resource "pv://?DEMO:Heartbeat&DEMO:Temperature&app=pv_table"
```

This opens a PV Table with both PVs. `app=probe` opens Probe instead.

## Display Builder

Display Builder is the Phoebus application for operator screens. Each screen is one `.bob` file (an XML text file), made in the Display Builder editor and shown by the Display Builder runtime. Both run inside Phoebus, and one button in the editor runs the screen being edited.

| Part | What it does |
| --- | --- |
| Widgets list | Lists every widget on the screen; clicking one selects it |
| Editor | Opens a `.bob` file for editing: widgets are dragged from the palette onto the screen and set up in the properties panel |
| Palette | The widgets, in groups: graphics (labels, rectangles, pictures), monitors (text update, LED, meters, plots), controls (text entry, buttons, sliders) and structure (groups, embedded screens) |
| Properties panel | The settings of the selected widget: position, size, colours, fonts and, for monitors and controls, the PV it connects to |
| Runtime | Shows the screen with live values. Opened from the editor with Execute Display, or straight from a `.bob` file |

![Phoebus with the Display Builder editor on the left, showing the widgets list, the screen being edited, the palette and the properties of the selected Temperature Text Update, and the same screen running in a second window on the right with live values from the demo IOC](images/phoebus-display-builder.png)

Figure 1. The Display Builder editor (1 to 4) and runtime (5) with the demo screen of Appendix B. The Temperature widget is selected, so the properties panel shows its PV Name. The runtime was moved into its own window by dragging its tab.

How a widget uses a PV:

- A monitor or control widget has a PV Name property. Typing `DEMO:Temperature` there connects the widget to that PV when the screen runs.
- Widgets show the PV’s alarm state with a coloured border, so an operator sees at once when a value is in alarm or not connected.
- Many widgets take units, limits and precision from the PV (its `EGU`, `DRVL` and `DRVH`, and `PREC` fields), so the screen and the record do not disagree.
- PV names can use macros, such as `$(P)Temperature`. One screen then serves several devices, as with macros in a database.

Where screens are kept:

- While a screen is being developed, it is kept in the engineer’s home directory, in Git, next to the IOC it belongs to. Appendix B puts the demo screen in `~/opcua-demo-ioc/opi/`.
- Where finished screens are deployed for end users is still to be agreed (see Scope).

The Display Builder chapters of the [Phoebus manual](https://control-system-studio.readthedocs.io/en/latest/app/display/editor/doc/index.html) describe every widget and property. Display Builder also comes with example screens: Applications > Display > Examples > Install Example Displays copies them to a folder you choose.

## Appendix A: Installation tutorial

Step by step, the commands that install and configure Phoebus on a host prepared with the EPICS Host Configuration Design, Appendix A. Run them in the order given, as an engineer (a member of the `engineers` group), in a terminal of a desktop login. Only Steps 4 and 6 use `sudo`.

### Step 1: Check Java and the EPICS environment

```text
java -version
env | grep ^EPICS
```

`java -version` should print `openjdk version "21.0.` followed by the update number. If `java` is not found, install the runtime as in Appendix A, Step 2 of the host configuration design. `env` should list `EPICS_CA_AUTO_ADDR_LIST=YES` and `EPICS_PVA_AUTO_ADDR_LIST=YES`.

### Step 2: Download and unpack Phoebus

Download the release archive into `~/downloads` :

```text
mkdir -p ~/downloads
cd ~/downloads

curl -L -O https://github.com/ControlSystemStudio/phoebus/releases/download/v6.0.0/phoebus-linux-6.0.0.tar.gz
```

List the directory the archive unpacks into:

```text
tar -tzf phoebus-linux-6.0.0.tar.gz | head -1
```

The output should be `product-6.0.0/`. Change to `/opt/epics/extensions`, unpack it there and rename it to `phoebus`:

```text
cd /opt/epics/extensions
tar -xzf ~/downloads/phoebus-linux-6.0.0.tar.gz
mv product-6.0.0 phoebus
ls phoebus
```

`ls` should list `doc`, `lib`, `phoebus.bat`, `phoebus.desktop`, `phoebus.sh`, `product-6.0.0.jar` and `README.md`. The archive does not mark `phoebus.sh` as executable, and its files are not writable by the group, so other engineers could not upgrade the installation. Fix both:

```text
chmod +x phoebus/phoebus.sh
chmod -R g+w phoebus
ls -l phoebus/phoebus.sh
```

The output should start with `-rwxrwxr-x` and show the group `engineers`.

### Step 3: Install the site settings

The site settings file comes ready-made from the folder [phoebus](https://github.com/Observatory-Sciences/epics4nasa/tree/main/phoebus) of the epics4nasa repository. The command expects a copy of the repository in your home directory, `~/epics4nasa`, cloned as in the OPC UA Demo IOC tutorial. No `sudo` is needed:

```text
install -m 664 ~/epics4nasa/phoebus/settings.ini /opt/epics/extensions/phoebus/settings.ini
```

Configuration explains each setting. On a host other than the archiver host, edit the installed file and replace `localhost` in the two `org.csstudio.trends.databrowser3` lines with the archiver host’s name.

Check that it is readable by everyone:

```text
ls -l /opt/epics/extensions/phoebus/settings.ini
```

The output should start with `-rw-rw-r--` and show the group `engineers`.

### Step 4: Put Phoebus on every user’s PATH

`/etc/profile.d/epics.sh` from the host setup already has a line for Phoebus, commented out. Open the file as root with `sudoedit /etc/profile.d/epics.sh` and find the last two lines:

```text
# Once Phoebus is installed, add its launcher directory, for example:
# export PATH=/opt/epics/extensions/phoebus:${PATH}
```

Replace them with:

```text
# Phoebus launcher
export PATH=/opt/epics/extensions/phoebus:${PATH}
```

Save the file, log out and back in, then check:

```text
which phoebus.sh
```

The output should be `/opt/epics/extensions/phoebus/phoebus.sh`.

### Step 5: Start Phoebus

```text
phoebus.sh
```

The launcher starts Phoebus in the background and gives the prompt back, but Phoebus keeps printing its log in this terminal. Among the first lines should be:

```text
2026-12-17 16:10:46 INFO [org.phoebus.product] Loading bundled settings from /opt/epics/extensions/phoebus/settings.ini
```

with today’s date and time, which shows that the site settings were read. Warnings about an unnamed module, a missing NLS value, the channel finder at `localhost:8080` and a missing memento are normal and can be ignored. The main window opens, titled CS-Studio, with a Welcome page: Phoebus is the code base of CS-Studio, and the release carries its name. The first time a user starts Phoebus the window is small, in the top left corner of the screen; maximise it. File > Exit closes Phoebus and saves the window layout for next time. Leave it open for the next step.

The channel finder warnings come back, each with a `java.net.ConnectException` and a stack trace, every time you type a PV name into a field that suggests names, such as Add PV in the Data Browser. Phoebus looks PV names up in a ChannelFinder service, which this site does not run, and Phoebus 6.0.0 has no setting to turn that lookup off. The warnings are harmless.

### Step 6: Add Phoebus to the desktop applications menu

A desktop entry lets every user, end users included, start Phoebus from the GNOME applications menu without a terminal. Create `/usr/share/applications/phoebus.desktop` as root with `sudoedit /usr/share/applications/phoebus.desktop`, and give it this content:

```text
[Desktop Entry]
Type=Application
Name=Phoebus
Comment=EPICS operator interface
Exec=/opt/epics/extensions/phoebus/phoebus.sh
Terminal=false
Categories=Science;Engineering;
```

The entry has no `Icon` line, because the release archive carries no icon file, so GNOME shows a generic icon. Check that the file is valid:

```text
desktop-file-validate /usr/share/applications/phoebus.desktop
```

The command prints nothing when the file is valid. Close Phoebus with File > Exit, then press the Super (Windows) key, type `Phoebus` and click the Phoebus entry. Phoebus should start as in Step 5. Started this way, Phoebus writes its log to the user’s system journal instead of a terminal.

If Phoebus is moved to another directory, change the `Exec` line to match.

### Step 7: Check that Phoebus reaches PVs

Start the OPC UA server simulation and the demo IOC, each in its own terminal, as in the OPC UA Demo IOC tutorial (Appendix B, Run the OPC UA server simulation, and Appendix A, Step 7). Check from a terminal that the PVs are served:

```text
caget DEMO:Heartbeat
```

Then, in Phoebus, click Probe on the toolbar (or open Applications > Display > Probe), type `DEMO:Heartbeat` in its PV Name field and press Enter. The value should count up once a second, with the alarm shown as `NONE - NO_ALARM`. If `caget` works but Probe does not, the fault is in the Phoebus settings (Step 3); if neither works, it is between the hosts or in the IOC.

Phoebus is now installed for every user of the host. Leave Phoebus, the IOC and the simulation running for Appendix B.

## Appendix B: First screen tutorial

Build a small operator screen for the demo heater with Display Builder, then run it to control the simulation. Phoebus, the demo IOC and the simulation must be running, as at the end of Appendix A.

The finished screen has a title and one row per PV:

| Row label | Widget (palette group) | PV Name | Shows or does |
| --- | --- | --- | --- |
| Temperature | Text Update (Monitors) | `DEMO:Temperature` | Measured temperature, with its units |
| Setpoint | Text Entry (Controls) | `DEMO:Setpoint` | Shows the setpoint and writes a new one when you type a value and press Enter |
| Heater | Boolean Button (Controls) | `DEMO:HeaterOn` | Switches the heater on and off; its built-in LED is lit while the heater is on |
| Status | Text Update (Monitors) | `DEMO:Status` | Off, Heating, At setpoint or Fault |
| Heartbeat | Text Update (Monitors) | `DEMO:Heartbeat` | Counts up once a second while the server is connected |

### Step 1: Make a folder for the screen

Keep the screen with its IOC, in a folder called `opi` (operator interface):

```text
mkdir -p ~/opcua-demo-ioc/opi
```

### Step 2: Create the screen

1. In Phoebus, open Applications > Display > New Display (Figure 2).
2. In Name, type `~/opcua-demo-ioc/opi/opcuaDemo.bob` and click Save (Figure 3).

![Phoebus Applications menu open at Display, with New Display highlighted](images/phoebus-new-display-menu.png)

Figure 2. Applications > Display > New Display.

![The save dialog with ~/opcua-demo-ioc/opi/opcuaDemo.bob typed in the Name field and the Save button marked](images/phoebus-new-display-save.png)

Figure 3. Type the full path and file name (1), then click Save (2).

The editor opens on a starter screen (Figure 4). Steps 3 and 4 reuse its title, label and Text Update.

![The Display Builder editor on a new screen, with the starter title, label, Text Update and comment, the palette search box and the Properties panel marked](images/phoebus-starter-screen.png)

Figure 4. The starter screen: a title (1), a label with a Text Update (2) and a comment (3). Find widgets with the palette search box (4); edit the selected widget in Properties (5).

### Step 3: Set the title

1. Click the title, My Display.
2. In Properties, set Text to `Heater demo` and press Enter (Figure 5).

![The title widget selected in the editor, with its Text property set to Heater demo](images/phoebus-set-title.png)

Figure 5. The selected title (1) and its Text property (2).

### Step 4: Make the temperature row

1. Click the label Some Value: and set its Text to `Temperature`.
2. Click the Text Update beside it and set its PV Name to `DEMO:Temperature` (Figure 6).
3. Click the comment, Some comment., and press Delete.

The editor shows PV names, not values. Values appear when the screen runs.

![The Text Update next to the Temperature label selected, with its PV Name set to DEMO:Temperature](images/phoebus-set-pv-name.png)

Figure 6. The selected Text Update (1) and its PV Name (2).

### Step 5: Add the other rows

For each remaining row of the table above:

1. Type the widget’s name in the palette search box and drag the widget onto the screen (Figure 7).
2. Set its PV Name.
3. Add a Label the same way to the left of the widget, with the row label as Text.
4. Save with Ctrl+S.

To copy a row instead, drag a box around its label and widget, press Ctrl+C, click an empty part of the screen and press Ctrl+V, then change Text and PV Name. Click the screen first: with a property field selected, Ctrl+V pastes into that field.

The Boolean Button already shows Off and On and has a built-in LED, so no separate LED is needed.

![The palette filtered to Text Entry, a new Text Entry on the screen below the temperature row, and its PV Name, X Position and Y Position properties](images/phoebus-add-widget.png)

Figure 7. Adding the Setpoint Text Entry: search the palette and drag the widget onto the screen (1); then set the new widget's (2) PV Name (3) and X and Y Position (4).

### Step 6: Run the screen

Click Execute Display, the green arrow (Figure 8). The screen opens in a new tab and connects to the PVs (Figure 9). Check that you can see the PVs live values updating on the widgets.

![The finished screen in the editor with five rows: Temperature, Setpoint, Heater, Status and Heartbeat, and the Execute Display button marked](images/phoebus-finished-editor.png)

Figure 8. The finished screen in the editor. Execute Display (1) runs it.

If every widget has a purple dash-dot border, the IOC is not connected to the simulation (Appendix A, Step 7).

![The running screen: Temperature 20.0 degC, Setpoint 50.0 degC, Heater Off, Status Off, Heartbeat 556](images/phoebus-runtime.png)

Figure 9. The screen running, with the simulation's starting values.

### Step 7: Control the heater

1. Click in Setpoint, type `30` and press Enter.
2. Click Heater. Its LED lights and Status shows Heating.
3. Wait about 30 s: Temperature reaches 30 and Status shows At setpoint (Figure 10).
4. Type `120` in Setpoint and press Enter. It shows 80, the record’s upper limit.
5. Click Heater again to switch it off.

![Two views of the running screen: just after switching the heater on, Status Heating at 22.7 degC; about 30 s later, Status At setpoint at 29.9 degC](images/phoebus-heater-control.png)

Figure 10. Heating towards a setpoint of 30 degC (1), then at the setpoint (2).

Phoebus is one more Channel Access client, so a terminal shows the same values:

```text
caget DEMO:Setpoint DEMO:HeaterOn
```

### Step 8: See a lost connection

1. Stop the simulation with Ctrl+C in the terminal window with the opc-ua sim (or disconnect the PLC). Within seconds every widget gets a purple dash-dot border and keeps its last value (Figure 11): the IOC marks its PVs INVALID.
2. Start the simulation again with `uv run opcua-sim.py`. The borders go once the IOC reconnects, and Setpoint and Heater return to 50 and Off.

![The running screen with a purple dash-dot border around every widget after the simulation stopped](images/phoebus-lost-connection.png)

Figure 11. The screen after the simulation stopped: every widget is disconnected.

When you have finished, close Phoebus with File > Exit, type `exit` at the IOC’s `epics>` prompt, and stop the simulation with Ctrl+C.
