#!/usr/bin/env bash
# ======================================================================
#  ONE-COMMAND SETUP for the Online Retail Store (Ubuntu / Debian / WSL)
#
#      ./setup.sh             install everything, load demo data
#      ./setup.sh --reset     same, but wipe and reload the database
#      ./setup.sh --no-web    skip Apache (terminal client only)
#      ./setup.sh --no-demo   empty store: products only, no demo orders
#
#  It installs the packages (gcc, make, MySQL, Apache), starts MySQL,
#  creates the database and its accounts, builds the programs and
#  installs the web pages. Safe to run again.
#  Afterwards:   ./start.sh   then   ./bin/ors_client
# ======================================================================
set -euo pipefail

DEMO=1 WEB=1 RESET=0 WEB_FAILED=0
for a in "$@"; do
    case $a in
        --reset)   RESET=1 ;;
        --no-web)  WEB=0 ;;
        --no-demo) DEMO=0 ;;
        -h|--help) sed -n 2,15p "$0"; exit 0 ;;
        *) echo "Unknown option: $a (see ./setup.sh --help)"; exit 2 ;;
    esac
done

B=$'\e[1m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' N=$'\e[0m'
step() { printf '\n%s==> %s%s\n' "$B" "$1" "$N"; }
die()  { printf '\n%sERROR: %s%s\n' "$R" "$1" "$N"; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)

# ---------------------------------------------------------------------
# 0. Checks
# ---------------------------------------------------------------------
[[ $(uname -s) == Linux ]] || die "This project needs Linux. On Windows, install WSL first (see START_HERE.md)."
command -v apt-get >/dev/null || die "This script needs an Ubuntu or Debian system (apt-get not found)."

# Inside WSL, a folder on the Windows drive (/mnt/c/...) is slow and does not
# support Linux permissions and file locks well: copy the project to the
# Linux home folder and continue from there.
if [[ $HERE == /mnt/* ]]; then
    DEST="$HOME/$(basename "$HERE")"
    step "Copying the project from the Windows drive to $DEST"
    mkdir -p "$DEST"
    cp -r "$HERE"/. "$DEST"/
    find "$DEST" -type f \( -name '*.sh' \) -exec chmod +x {} +
    echo "From now on, use the copy in your Linux home folder:"
    echo "    ${B}cd $DEST${N}"
    exec "$DEST/setup.sh" "$@"
fi
cd "$HERE"

if [[ $(id -u) -eq 0 ]]; then SUDO=""; else SUDO="sudo"; fi
export SUDO
if [[ -n $SUDO ]]; then
    echo "Some steps need administrator rights: enter ${B}your Linux password${N} if asked."
    sudo -v || die "sudo is required."
fi

# ---------------------------------------------------------------------
# 1. Packages
# ---------------------------------------------------------------------
step "1/6  Installing packages (compiler, MySQL, Apache)"
# (read the whole output first: 'grep -q' closing the pipe early would trip pipefail)
has_candidate() { local out; out=$(apt-cache policy "$1" 2>/dev/null || true); [[ $out == *"Candidate: "[0-9]* ]]; }
$SUDO apt-get update -qq
DB_SERVER=mysql-server DB_DEV=libmysqlclient-dev
if ! has_candidate mysql-server; then          # Debian ships MariaDB instead
    DB_SERVER=default-mysql-server DB_DEV=default-libmysqlclient-dev
fi
PKGS=(build-essential "$DB_SERVER" "$DB_DEV")
[[ $WEB == 1 ]] && PKGS+=(apache2 apache2-utils)
$SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${PKGS[@]}" >/dev/null
echo "Installed: ${PKGS[*]}"

# ---------------------------------------------------------------------
# 2. Start MySQL
# ---------------------------------------------------------------------
step "2/6  Starting MySQL"
$SUDO service mysql start >/dev/null 2>&1 || $SUDO service mariadb start >/dev/null 2>&1 || true
for i in $(seq 1 30); do
    $SUDO mysqladmin ping --silent >/dev/null 2>&1 && break
    sleep 1
    [[ $i == 30 ]] && die "MySQL did not start. Try: sudo service mysql start"
done
echo "MySQL is running."

# ---------------------------------------------------------------------
# 3. Database
# ---------------------------------------------------------------------
step "3/6  Creating the database"
EXISTS=$($SUDO mysql -N -e "SHOW DATABASES LIKE 'retail_store'" 2>/dev/null || true)
if [[ -n $EXISTS && $RESET == 0 ]]; then
    echo "Database 'retail_store' already exists: kept as it is (use --reset to reload it)."
    $SUDO mysql < sql/db_users.sql            # make sure the accounts exist
else
    if [[ -n $EXISTS ]]; then
        echo "Removing the old database (--reset)"
        $SUDO mysql -e "DROP DATABASE retail_store"
    fi
    if [[ $DEMO == 1 ]]; then ./scripts/setup_db.sh --demo; else ./scripts/setup_db.sh; fi
fi

# ---------------------------------------------------------------------
# 4. Build
# ---------------------------------------------------------------------
step "4/6  Building the programs"
make
[[ -f config/server.conf ]] || { cp config/server.conf.example config/server.conf; chmod 600 config/server.conf; }

# ---------------------------------------------------------------------
# 5. Web pages
# ---------------------------------------------------------------------
if [[ $WEB == 1 ]]; then
    step "5/6  Installing the web pages into Apache"
    if ! ORS_WEB_PASSWORD=${ORS_WEB_PASSWORD:-Admin@123} ./scripts/install_web.sh; then
        WEB_FAILED=1
        echo "${Y}Warning${N}: the web pages were installed but Apache did not start."
        echo "The terminal client works without it. See the note at the end."
    fi
else
    step "5/6  Web pages skipped (--no-web)"
fi

# ---------------------------------------------------------------------
# 6. Quick check
# ---------------------------------------------------------------------
step "6/6  Checking the database connection"
if mysql -h 127.0.0.1 -u ors_app -pOrsApp@2025 -N -e "SELECT COUNT(*) FROM retail_store.products" 2>/dev/null | grep -q '^[0-9]'; then
    echo "${G}OK${N}: the store database is reachable with the application account."
else
    echo "${Y}Warning${N}: could not log in as ors_app. See docs/INSTALLATION.md, section 8 (Troubleshooting)."
fi

cat <<EOF

${G}${B}Setup complete.${N}

  Start the store:      ${B}./start.sh${N}
  Open the client:      ${B}./bin/ors_client${N}
  Run the tests:        ${B}make test${N}        (adds test data; ./setup.sh --reset cleans it)
  Stop the store:       ${B}./stop.sh${N}

  Logins:  admin / Admin@123      customers: aarav, priya, rohan / Demo@1234
EOF
if [[ $WEB == 1 ]]; then
    cat <<EOF
  Web:     http://localhost/ors/   (reports page login: admin / ${ORS_WEB_PASSWORD:-Admin@123})
EOF
fi
if [[ $WEB_FAILED == 1 ]]; then
    cat <<EOF

${Y}Note:${N} Apache could not start, usually because another program already uses
port 80 (another web server, or Apache in a different WSL distribution).
Stop that program, then run:  ${B}sudo service apache2 start${N}
EOF
fi
echo
