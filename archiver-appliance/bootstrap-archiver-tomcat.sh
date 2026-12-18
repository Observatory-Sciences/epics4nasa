#!/bin/bash
# Create the EPICS Archiver Appliance's four Tomcat instances, one per web app,
# and copy in the configuration files from this folder.
#
# Usage:
#   ./bootstrap-archiver-tomcat.sh RELEASE_FOLDER [ARCHIVER_FOLDER]
# for example:
#   ./bootstrap-archiver-tomcat.sh ~/downloads/archappl-2.5.0
#
# RELEASE_FOLDER holds the unpacked release: mgmt.war, engine.war, etl.war and
# retrieval.war. ARCHIVER_FOLDER is where the archiver is created, by default
# /opt/epics/extensions/archappl. Run it as an engineer, without sudo.
#
# For each web app it creates a Tomcat instance directory (CATALINA_BASE):
#   <app>/conf     Tomcat's default configuration from tomcat10-user, then
#                  this folder's <app>/conf files on top (server.xml, and for
#                  mgmt context.xml)
#   <app>/lib      empty, except mgmt's: the MariaDB JDBC driver
#   <app>/webapps/<app>   the web app, unpacked from <app>.war
#   <app>/temp, <app>/work   links to the scratch space that systemd creates
#                  in /var/cache/archappl/<app>
# and the configuration that the four share, in conf/: this folder's
# appliances.xml, policies.py, log4j2.xml and logging.properties.
#
# It stops without changing anything if ARCHIVER_FOLDER already exists, so it
# can never overwrite a configured archiver (and the database password in
# mgmt/conf/context.xml). To upgrade, follow "Upgrading" in the archiver
# report instead.

set -euo pipefail

RELEASE=${1:?"Usage: $0 RELEASE_FOLDER [ARCHIVER_FOLDER]"}
ARCHAPPL=${2:-/opt/epics/extensions/archappl}
APPS="mgmt engine etl retrieval"
JAR=/usr/lib/jvm/java-25-openjdk-amd64/bin/jar
SKEL=/usr/share/tomcat10/skel/conf
# The folder this script is in: the repository's archiver-appliance folder.
REPO=$(cd "$(dirname "$0")" && pwd)

# Check everything first, so that a failure leaves nothing half-made.
RELEASE=$(cd "$RELEASE" && pwd)
for app in $APPS; do
    [ -f "$RELEASE/$app.war" ] || { echo "Missing $RELEASE/$app.war" >&2; exit 1; }
done
[ -x "$JAR" ] || { echo "Missing $JAR: install openjdk-25-jdk-headless" >&2; exit 1; }
[ -d "$SKEL" ] || { echo "Missing $SKEL: install tomcat10-user" >&2; exit 1; }
if [ -e "$ARCHAPPL" ]; then
    echo "$ARCHAPPL already exists: nothing changed" >&2
    exit 1
fi

echo "Creating $ARCHAPPL"
mkdir -p "$ARCHAPPL/conf"
cd "$ARCHAPPL"

for app in $APPS; do
    echo "  $app: Tomcat instance and web app"
    mkdir -p "$app/conf" "$app/lib" "$app/webapps/$app"
    cp "$SKEL"/* "$app/conf/"
    # The four Tomcats share conf/logging.properties (LOGGING_CONFIG in the
    # unit file), so each instance's own copy would only mislead.
    rm "$app/conf/logging.properties"
    (cd "$app/webapps/$app" && "$JAR" -xf "$RELEASE/$app.war")
    ln -s "/var/cache/archappl/$app/temp" "$app/temp"
    ln -s "/var/cache/archappl/$app/work" "$app/work"
done

# Only mgmt uses the configuration database, so only its Tomcat needs the
# driver. The mgmt web app ships with it.
cp mgmt/webapps/mgmt/WEB-INF/lib/mariadb-java-client-*.jar mgmt/lib/

echo "  configuration files from $REPO"
cp -r "$REPO/conf" "$ARCHAPPL/"
for app in $APPS; do
    cp "$REPO/$app/conf"/* "$app/conf/"
done

# Other engineers can change every file, and epics can read them.
chmod -R u+rwX,g+rwX,o+rX "$ARCHAPPL"

echo "Done. Next: replace ARCHIVER_HOST in $ARCHAPPL/conf/appliances.xml"
