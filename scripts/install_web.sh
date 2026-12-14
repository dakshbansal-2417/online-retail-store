#!/usr/bin/env bash
# Install the CGI programs and landing page into Apache.
# Usage:  ./scripts/install_web.sh        (asks for the sudo password)
#         ORS_WEB_PASSWORD=secret ./scripts/install_web.sh   (no password prompt)
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(id -u) -eq 0 ]]; then SUDO=""; else SUDO="sudo"; fi

make cgi

echo ">> Enabling Apache CGI module"
$SUDO a2enmod cgid >/dev/null 2>&1 || $SUDO a2enmod cgi

echo ">> Installing CGI programs to /usr/lib/cgi-bin/ors"
$SUDO install -d -m 755 /usr/lib/cgi-bin/ors
$SUDO install -m 755 bin/catalog.cgi bin/reports.cgi /usr/lib/cgi-bin/ors/

echo ">> Installing landing page to /var/www/ors"
$SUDO install -d -m 755 /var/www/ors
$SUDO install -m 644 web/index.html /var/www/ors/index.html

echo ">> Installing database settings to /etc/ors/web.conf"
$SUDO install -d -m 755 /etc/ors
if [[ ! -f /etc/ors/web.conf ]]; then
    $SUDO install -m 640 -g www-data config/web.conf.example /etc/ors/web.conf
    # Inside WSL with no local MySQL: the database runs on Windows
    if grep -qi microsoft /proc/version && [[ ! -S /var/run/mysqld/mysqld.sock ]]; then
        $SUDO sed -i 's/^db_host = .*/db_host = wsl-host/' /etc/ors/web.conf
        echo "   (WSL detected: web pages will use the MySQL server on Windows)"
    fi
fi

if [[ ! -f /etc/ors/htpasswd ]]; then
    echo ">> Create the login for the admin reports page (user: admin)"
    if [[ -n ${ORS_WEB_PASSWORD:-} ]]; then
        printf '%s\n' "$ORS_WEB_PASSWORD" | $SUDO htpasswd -ci /etc/ors/htpasswd admin
    else
        $SUDO htpasswd -c /etc/ors/htpasswd admin
    fi
    $SUDO chgrp www-data /etc/ors/htpasswd
    $SUDO chmod 640 /etc/ors/htpasswd
fi

echo ">> Enabling site configuration"
$SUDO install -m 644 apache/ors.conf /etc/apache2/conf-available/ors.conf
$SUDO a2enconf ors >/dev/null
$SUDO apache2ctl configtest
if ! { $SUDO service apache2 restart >/dev/null 2>&1 || $SUDO systemctl restart apache2 >/dev/null 2>&1; }; then
    echo "!! Apache could not start. Is another program using port 80?"
    echo "   Check with:  sudo ss -ltnp 'sport = :80'"
    exit 3
fi

echo
echo "Done. Open:  http://localhost/ors/"
