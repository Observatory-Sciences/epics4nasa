#!/usr/bin/env bash
# Quick check of the Grafana service on the archiver host.
#
# Usage: check-grafana.sh [PV ...]      (default PV: DEMO:Heartbeat)
#
# Prints one PASS or FAIL line per check and exits 0 only if all pass.
# The data queries need the Grafana admin password in the environment
# variable GRAFANA_ADMIN_PASSWORD. Set it without it showing on screen or
# in the shell history:
#
#   read -rs GRAFANA_ADMIN_PASSWORD && export GRAFANA_ADMIN_PASSWORD
#
# Needs curl and jq. Reads the journal with sudo.

set -u

GRAFANA=http://localhost:3000
DS_UID=epics-archiver
PLUGIN_ID=sasaki77-archiverappliance-datasource
DASHBOARD_UID=opcua-demo
DEMO_PVS=(DEMO:Temperature DEMO:Setpoint DEMO:HeaterOn DEMO:Status DEMO:Heartbeat)

failures=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }

# curl as the admin user; the password goes to curl on a pipe, so it never
# appears on a command line (visible in ps) or in a file.
admin_curl() {
    printf 'user = "admin:%s"\n' "$GRAFANA_ADMIN_PASSWORD" | curl -s -K - "$@"
}

# 1. Service running
state=$(systemctl is-active grafana-server 2>/dev/null)
if [ "$state" = active ]; then
    pass "grafana-server is active"
else
    fail "grafana-server is '${state:-unknown}', not active"
    echo "Grafana is not running; skipping the other checks."
    exit 1
fi

# 2. Health endpoint
db=$(curl -s "$GRAFANA/api/health" | jq -r .database 2>/dev/null)
if [ "$db" = ok ]; then
    pass "/api/health reports database ok"
else
    fail "/api/health database is '${db:-no reply}', not ok"
fi

# 3. Anonymous access: may list dashboards, may not change the data source.
#    (Every Viewer may read the data source's settings, which hold no
#    secrets: dashboards need them to run their queries.)
code=$(curl -s -o /dev/null -w '%{http_code}' "$GRAFANA/api/search")
if [ "$code" = 200 ]; then
    pass "anonymous user can list dashboards (HTTP 200)"
else
    fail "anonymous /api/search returned HTTP $code, expected 200"
fi
# Asks Grafana what an anonymous user may do; changes nothing. Viewers get
# false for both; Editors and Admins would get true.
rights=$(curl -s "$GRAFANA/api/dashboards/uid/$DASHBOARD_UID" | jq -c '.meta | {canEdit, canSave}' 2>/dev/null)
if [ "$rights" = '{"canEdit":false,"canSave":false}' ]; then
    pass "anonymous user is a Viewer: cannot edit or save dashboards"
else
    fail "anonymous user's rights are ${rights:-unknown}, expected canEdit and canSave false (role Viewer)"
fi

# 4. Demo dashboard: provisioned, readable without login, cannot be saved
dash=$(curl -s -w '\n%{http_code}' "$GRAFANA/api/dashboards/uid/$DASHBOARD_UID")
code=$(tail -n 1 <<<"$dash")
dash=$(sed '$d' <<<"$dash")
folder=$(jq -r '.meta.folderTitle // empty' <<<"$dash" 2>/dev/null)
provisioned=$(jq -r '.meta.provisioned // false' <<<"$dash" 2>/dev/null)
if [ "$code" = 200 ] && [ "$folder" = epics4nasa ] && [ "$provisioned" = true ]; then
    pass "anonymous user can open dashboard $DASHBOARD_UID (folder $folder, provisioned)"
else
    fail "dashboard $DASHBOARD_UID: HTTP $code, folder '${folder}', provisioned $provisioned"
fi
if [ "$code" = 200 ]; then
    other_ds=$(jq -r --arg uid "$DS_UID" \
        '[.dashboard.panels[].targets[]? | select(.datasource.uid != $uid)] | length' <<<"$dash")
    missing=()
    for pv in "${DEMO_PVS[@]}"; do
        jq -e --arg pv "$pv" 'any(.dashboard.panels[].targets[]?; .target == $pv)' \
            <<<"$dash" > /dev/null || missing+=("$pv")
    done
    if [ "$other_ds" = 0 ] && [ ${#missing[@]} -eq 0 ]; then
        pass "dashboard queries all five demo PVs through data source $DS_UID"
    else
        fail "dashboard: $other_ds queries use another data source; PVs missing: ${missing[*]:-none}"
    fi
fi
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
    -d "{\"dashboard\":{\"uid\":\"$DASHBOARD_UID\",\"title\":\"OPC UA demo\"},\"overwrite\":true}" \
    "$GRAFANA/api/dashboards/db")
if [ "$code" = 401 ] || [ "$code" = 403 ]; then
    pass "anonymous user cannot save dashboards (HTTP $code)"
else
    fail "anonymous dashboard save returned HTTP $code, expected 401 or 403"
fi

# 5. Plugin loaded (it is unsigned, so Grafana logs that it permits it)
if sudo journalctl -u grafana-server -b --no-pager \
        | grep 'Permitting unsigned plugin' | grep -q "pluginId=$PLUGIN_ID"; then
    pass "unsigned plugin $PLUGIN_ID permitted at start-up"
else
    fail "no 'Permitting unsigned plugin' line for $PLUGIN_ID in this boot's journal"
fi

# 6. Real queries through the data source. "Save & test" in the web UI is no
#    proof: this plugin's health check always reports success.
if [ -z "${GRAFANA_ADMIN_PASSWORD:-}" ]; then
    fail "GRAFANA_ADMIN_PASSWORD is not set; cannot run data queries (see the top of this script)"
else
    pvs=("$@")
    [ ${#pvs[@]} -eq 0 ] && pvs=(DEMO:Heartbeat)
    for pv in "${pvs[@]}"; do
        body=$(jq -nc --arg pv "$pv" --arg uid "$DS_UID" \
            '{from: "now-5m", to: "now",
              queries: [{refId: "A", datasource: {uid: $uid}, target: $pv, operator: "raw"}]}')
        reply=$(admin_curl -X POST -H 'Content-Type: application/json' \
            -d "$body" "$GRAFANA/api/ds/query")
        n=$(jq -r '.results.A.frames[0].data.values[1] | length' <<<"$reply" 2>/dev/null)
        err=$(jq -r '.results.A.error // .message // empty' <<<"$reply" 2>/dev/null)
        if [ -z "$err" ] && [ "${n:-0}" -ge 1 ] 2>/dev/null; then
            pass "query $pv: $n samples in the last 5 minutes"
        else
            fail "query $pv: ${err:-no samples in the last 5 minutes}"
        fi
    done
fi

# 7. grafana.ini as the package installed it: all our settings are in the
# drop-in. Compares only the setting lines with the package's sample.ini, so
# an upgrade that changes sample.ini's comments does not count as an edit
# (upgrades never replace an existing grafana.ini).
settings_only() { grep -Ev '^[[:space:]]*([;#]|$)' "$1"; }
if diff <(sudo cat /etc/grafana/grafana.ini | settings_only /dev/stdin) \
        <(settings_only /usr/share/grafana/conf/sample.ini) >/dev/null; then
    pass "/etc/grafana/grafana.ini has the package's settings, no edits"
else
    fail "/etc/grafana/grafana.ini settings differ from the package's sample.ini; see: sudo diff /usr/share/grafana/conf/sample.ini /etc/grafana/grafana.ini"
fi

echo
if [ "$failures" -eq 0 ]; then
    echo "All checks passed."
    exit 0
fi
echo "$failures check(s) failed."
exit 1
