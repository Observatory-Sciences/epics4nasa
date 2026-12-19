#!/bin/bash
# Install the epics4nasa Grafana configuration on the archiver host and set
# the Grafana admin password.
#
# Usage:
#   ./bootstrap-grafana-config.sh                         install, first time
#   ./bootstrap-grafana-config.sh --reset-admin-password  set a new password
#
# Run it as an engineer, from any folder, after the grafana package and the
# archiver data source plugin are installed; it asks for sudo. It takes the
# files from the folder it is in (the folder grafana of the epics4nasa
# repository).
#
# It:
#   1. installs the systemd drop-in grafana-server.service.d/epics4nasa.conf
#      (our Grafana settings) and reloads systemd
#   2. installs the data source and dashboard provisioning files and the demo
#      dashboard in /etc/grafana, readable by root and the grafana group only
#   3. on a new installation (no /var/lib/grafana/grafana.db yet), asks for
#      the admin password twice and sets it, which also creates grafana.db.
#      Grafana never runs with its default password, admin. On an existing
#      installation the password is left as it is, unless the script is run
#      with --reset-admin-password.
#   4. restarts grafana-server if it is already running, so it reads the new
#      files. It does not start or enable it.
#
# Run it again after changing a file in the repository: it installs the files
# again and leaves the password alone.

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DROPIN_DIR=/etc/systemd/system/grafana-server.service.d
PROVISIONING=/etc/grafana/provisioning
DASHBOARDS=/etc/grafana/dashboards/epics4nasa
GRAFANA_DB=/var/lib/grafana/grafana.db

reset_password=false
case "${1:-}" in
    "") ;;
    --reset-admin-password) reset_password=true ;;
    *) echo "Usage: $0 [--reset-admin-password]" >&2; exit 1 ;;
esac

# Check everything first, so that a failure leaves nothing half-made.
command -v grafana >/dev/null && [ -d /etc/grafana ] || {
    echo "Grafana is not installed: install the grafana package first" >&2
    exit 1
}
for f in grafana-server.service.d/epics4nasa.conf \
         provisioning/datasources/epics-archiver.yaml \
         provisioning/dashboards/epics4nasa.yaml \
         dashboards/opcua-demo.json; do
    [ -f "$HERE/$f" ] || { echo "Missing $HERE/$f" >&2; exit 1; }
done

# sudo -u grafana cannot test the file, as /var/lib/grafana is not readable
# by everyone; ask root.
new_install=true
sudo test -e "$GRAFANA_DB" && new_install=false

set_password=false
if $new_install || $reset_password; then
    set_password=true
    # Ask before changing anything, so a typing mistake changes nothing.
    # The password never appears on screen, in the shell history or in a file.
    read -rsp 'New Grafana admin password: ' password; echo
    read -rsp 'Type it again: ' password2; echo
    if [ -z "$password" ] || [ "$password" != "$password2" ]; then
        echo "The passwords are empty or do not match: nothing changed" >&2
        exit 1
    fi
    unset password2
fi

echo "Installing the service settings in $DROPIN_DIR"
sudo install -d -m 755 "$DROPIN_DIR"
sudo install -m 644 "$HERE/grafana-server.service.d/epics4nasa.conf" "$DROPIN_DIR/"
sudo systemctl daemon-reload

echo "Installing the provisioning files and the demo dashboard in /etc/grafana"
sudo install -o root -g grafana -m 640 \
    "$HERE/provisioning/datasources/epics-archiver.yaml" "$PROVISIONING/datasources/"
sudo install -o root -g grafana -m 640 \
    "$HERE/provisioning/dashboards/epics4nasa.yaml" "$PROVISIONING/dashboards/"
sudo install -d -o root -g grafana -m 755 "$DASHBOARDS"
sudo install -o root -g grafana -m 640 "$HERE/dashboards/opcua-demo.json" "$DASHBOARDS/"

if $set_password; then
    echo "Setting the admin password"
    # Run as grafana, so a new grafana.db belongs to it, and from /: in a
    # folder the grafana account cannot read, grafana cli stops with
    # "panic: error getting work directory". The password goes in on
    # standard input, so it never shows in the process list.
    (cd / && printf '%s\n' "$password" |
        sudo -u grafana grafana cli admin reset-admin-password --password-from-stdin \
        >/dev/null)
    unset password
    echo "Admin password set"
else
    echo "Existing installation: admin password left as it is"
fi

if systemctl is-active --quiet grafana-server; then
    echo "Restarting grafana-server"
    sudo systemctl restart grafana-server
fi

echo "Done."
