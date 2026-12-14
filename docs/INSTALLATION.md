# Installation Guide

These steps work on **Ubuntu 22.04 / 24.04**, either installed directly or inside
**WSL on Windows**. Commands are typed in a Linux terminal.

> **Quick way:** `bash setup.sh` in the project folder does sections 1–6 for you
> (packages, database with demo data, build, web pages). Then run `./start.sh`.
> The beginner guide is [START_HERE.md](../START_HERE.md). The sections below
> explain each step, for doing it by hand or when something goes wrong.

## 1. Install the required packages

```bash
sudo apt update
sudo apt install -y build-essential git mysql-server libmysqlclient-dev apache2 apache2-utils
```

| Package | Why |
|---|---|
| build-essential | gcc and make |
| mysql-server | the database |
| libmysqlclient-dev | MySQL C API headers and library (`mysql.h`, `mysql_config`) |
| apache2, apache2-utils | web server and the `htpasswd` tool |

Start MySQL. On WSL, services do not start by themselves:

```bash
sudo service mysql start
```

## 2. Get the source code and build it

```bash
git clone https://github.com/dakshbansal-2417/online-retail-store.git
cd online-retail-store
make
```

Or, without git: on the GitHub page click **Code → Download ZIP**, then

```bash
sudo apt install -y unzip
unzip online-retail-store-main.zip
cd online-retail-store-main
make
```

If you unzipped it in Windows, open the folder from WSL instead
(for example `cd /mnt/c/Users/<you>/Downloads/online-retail-store-main`) and run
`make` there. Everything else in this guide is the same.

This produces:

```
bin/ors_server     bin/ors_client     bin/ors_loadtest
bin/catalog.cgi    bin/reports.cgi
```

To build only the client on a machine without MySQL, run `make client`.

## 3. Create the database

```bash
./scripts/setup_db.sh --demo
```

The script runs these files as the MySQL root user:

1. `sql/schema.sql` creates the `retail_store` database, tables and views
2. `sql/db_users.sql` creates the MySQL accounts `ors_app` (server) and `ors_web` (web pages, read-only)
3. `sql/seed.sql` adds 17 products
4. `sql/sample_data.sql` adds 3 demo customers and two weeks of orders. It only runs with `--demo`; leave it out for an empty store.

It also copies `config/server.conf.example` to `config/server.conf` with mode 600.

> **Passwords:** the default MySQL passwords are in `sql/db_users.sql`. If you
> change them, put the same values in `config/server.conf` (`db_pass`) and
> `/etc/ors/web.conf`.

### 3b. Alternative: MySQL installed on Windows, server running in WSL

If MySQL Server 8 is already installed on Windows, you don't need `mysql-server` in WSL.
Install only `libmysqlclient-dev` in WSL. Then load the database from **Windows
PowerShell**, inside the project folder. Run one file per command, and type your
MySQL root password when asked:

```powershell
$mysql = "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe"
& $mysql -u root -p -e "source sql/schema.sql"
& $mysql -u root -p -e "source sql/db_users_remote.sql"
& $mysql -u root -p -e "source sql/seed.sql"
& $mysql -u root -p -e "source sql/sample_data.sql"
```

To start again later from a clean demo database (this **deletes all orders and
customers**), run `& $mysql -u root -p -e "source sql/reset_demo.sql"`, then
restart `ors_server` so it re-creates the admin account.

`db_users_remote.sql` creates the accounts for `'%'` (any host). Connections from
WSL arrive from the WSL virtual network, not from `localhost`.

In `config/server.conf` set:

```
db_host = wsl-host
```

`wsl-host` is a special value: the server reads the kernel routing table
(`/proc/net/route`) and connects to the Windows machine automatically, even when
its IP changes after a reboot. Use the same setting in `/etc/ors/web.conf` for
the web pages.

## 4. Start the server

Easiest: `./start.sh` starts MySQL and Apache if needed, then the server in the
background. `./stop.sh` stops it. `./start.sh -f` keeps it in the terminal.

Or directly:

```bash
./bin/ors_server            # foreground, logs also shown on screen
```

The first time it starts, it creates the admin account from `config/server.conf`
(`admin` / `Admin@123`). Log in and change that password from the admin menu.

Other ways to run it:

```bash
./bin/ors_server -p 9000                 # different port
./bin/ors_server -d                      # background daemon (log: logs/server.log)
kill -USR1 $(cat logs/server.pid)        # write statistics to the log
kill -HUP  $(cat logs/server.pid)        # reopen the log file
kill       $(cat logs/server.pid)        # graceful shutdown (SIGTERM)
```

## 5. Start the client

In a second terminal:

```bash
./bin/ors_client                     # connects to 127.0.0.1:8080
./bin/ors_client 192.168.1.20 8080   # server on another machine (see note)
```

**Note:** by default the server only accepts connections from its own computer
(`bind_address = 127.0.0.1` in `config/server.conf`). To let a client on another
machine connect, set `bind_address = 0.0.0.0` and restart the server. Traffic is
not encrypted, so do this only on a trusted, firewalled network (e.g. the lab LAN).

## 6. Install the web pages (Apache)

```bash
./scripts/install_web.sh
```

The script:
- builds the CGI programs
- enables `mod_cgid`
- copies them to `/usr/lib/cgi-bin/ors/`
- copies the landing page to `/var/www/ors/`
- installs `/etc/ors/web.conf`
- asks for a password for the reports page (user `admin`)
- enables `apache/ors.conf` and restarts Apache

On WSL, start Apache with `sudo service apache2 start` if it is not running.

Open in a browser:
- http://localhost/ors/ (landing page)
- http://localhost/ors-cgi/catalog.cgi (product catalogue)
- http://localhost/ors-cgi/reports.cgi (admin reports, login required)

## 7. Run the tests

With the server running, in another terminal:

```bash
make test        # 80 end-to-end checks; prints PASS/FAIL and "N passed, M failed"
```

The tests add a few customers, orders and a test product. Reset the database
afterwards if you want clean demo data (section 3 or 3b).

To run only the concurrency test:

```bash
# 20 customers race for 5 units of product 3: exactly 5 orders must succeed
./bin/ors_loadtest -i 3 -n 20 -s 5 -a admin -w 'Admin@123'

# same, paying by card, so every order also forks a payment-gateway process
./bin/ors_loadtest -i 3 -n 12 -s 4 -m card -a admin -w 'Admin@123'
```

Raise `max_clients` in `config/server.conf` above 20 for larger runs.

## 8. Troubleshooting

| Problem | Fix |
|---|---|
| `mysql_config not found` while building | `sudo apt install libmysqlclient-dev` |
| `Can't connect to local MySQL server through socket` | `sudo service mysql start` |
| `Access denied for user 'ors_app'` | Passwords in `config/server.conf` and `sql/db_users.sql` do not match. Fix one and rerun `sudo mysql < sql/db_users.sql` |
| `Database schema missing` | Run `./scripts/setup_db.sh` |
| `Another ORS server is already running` | A server is already running: `kill $(cat logs/server.pid)` |
| `Address already in use` | Use another port: `./bin/ors_server -p 9090` and `./bin/ors_client 127.0.0.1 9090` |
| Web page shows "database is not reachable" | Check `/etc/ors/web.conf` and `sudo tail /var/log/apache2/error.log` |
| Client says "Server busy" | `max_clients` has been reached. Increase it in the config file |
| Setup says "Apache could not start" | Another program uses port 80 (another web server, or Apache in another WSL distribution). Stop it, then `sudo service apache2 start` |
| Want clean demo data again | `bash setup.sh --reset` |

## 9. Uninstall

```bash
sudo mysql -e "DROP DATABASE retail_store; DROP USER 'ors_app'@'localhost'; DROP USER 'ors_web'@'localhost';"
sudo a2disconf ors && sudo service apache2 reload
sudo rm -rf /usr/lib/cgi-bin/ors /var/www/ors /etc/ors /etc/apache2/conf-available/ors.conf
```
