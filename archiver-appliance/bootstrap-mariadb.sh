#!/bin/bash
# Create the EPICS Archiver Appliance's configuration database in MariaDB and
# give the mgmt web app its password.
#
# Usage:
#   export DB_PASSWORD=$(openssl rand -hex 16)
#   ./bootstrap-mariadb.sh [ARCHIVER_FOLDER]
#
# DB_PASSWORD is the password for the new MariaDB user archappl: letters,
# digits, - and _ only. ARCHIVER_FOLDER is the archiver made by
# bootstrap-archiver-tomcat.sh, by default /opt/epics/extensions/archappl.
# Run it as an engineer; it asks for sudo once, for MariaDB's root account.
#
# It:
#   1. creates the database archappl and the user archappl@localhost, who
#      may use only that database
#   2. creates the archiver's tables with the script in the mgmt web app
#   3. puts the password into mgmt/conf/context.xml, in place of
#      password="ARCHAPPL_DB_PASSWORD" (only there, not in the comments)
#   4. lets only engineers and epics read context.xml, as it now holds the
#      password
#
# It stops without changing anything if context.xml already has a password
# or if the database or user already exist.

set -euo pipefail

ARCHAPPL=${1:-/opt/epics/extensions/archappl}
CONTEXT=$ARCHAPPL/mgmt/conf/context.xml
SCHEMA=$ARCHAPPL/mgmt/webapps/mgmt/install/archappl_mysql.sql

# Check everything first, so that a failure leaves nothing half-made.
if [ -z "${DB_PASSWORD:-}" ]; then
    echo "DB_PASSWORD is not set. Make one with:" >&2
    echo "  export DB_PASSWORD=\$(openssl rand -hex 16)" >&2
    exit 1
fi
# The password goes into an XML file and an SQL statement, so keep to
# characters that need no quoting in either.
if [[ ! $DB_PASSWORD =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "DB_PASSWORD may only hold letters, digits, - and _" >&2
    exit 1
fi
[ -f "$SCHEMA" ] || { echo "Missing $SCHEMA: run bootstrap-archiver-tomcat.sh first" >&2; exit 1; }
PLACEHOLDER='password="ARCHAPPL_DB_PASSWORD"'
grep -qF "$PLACEHOLDER" "$CONTEXT" || {
    echo "$CONTEXT has no ARCHAPPL_DB_PASSWORD placeholder: nothing changed" >&2
    exit 1
}
if [ -n "$(sudo mariadb -N -e "SHOW DATABASES LIKE 'archappl'; SELECT user FROM mysql.user WHERE user = 'archappl'")" ]; then
    echo "The MariaDB database or user archappl already exists: nothing changed" >&2
    exit 1
fi

# On Ubuntu, MariaDB's root account logs in through sudo, with no password.
# The SQL goes in on standard input, so the password never shows in the
# process list.
echo "Creating the database and user archappl"
sudo mariadb <<EOF
CREATE DATABASE archappl;
CREATE USER 'archappl'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL PRIVILEGES ON archappl.* TO 'archappl'@'localhost';
EOF

echo "Creating the archiver's tables"
MYSQL_PWD=$DB_PASSWORD mariadb --user=archappl archappl < "$SCHEMA"
MYSQL_PWD=$DB_PASSWORD mariadb --user=archappl archappl -e "SHOW TABLES"

echo "Putting the password into $CONTEXT"
content=$(<"$CONTEXT")
printf '%s\n' "${content//"$PLACEHOLDER"/"password=\"$DB_PASSWORD\""}" > "$CONTEXT"
setfacl -m g:epics:r "$CONTEXT"
chmod 660 "$CONTEXT"

echo "Done. The password is not needed again: if it is lost, set a new one"
echo "in MariaDB and in $CONTEXT."
