# Start here: run the store on your own computer

You need **Ubuntu Linux** (or Debian). On **Windows**, you get Ubuntu for free
through WSL; step 0 shows how. Setup takes about 5–10 minutes, mostly downloading.

---

## 0. Windows only: install Ubuntu (WSL)

Skip this if you already use Linux, or if you already have "Ubuntu" in the Start menu.

1. Right-click **Start → Terminal (Admin)** (or **Windows PowerShell (Admin)**) and run:
   ```powershell
   wsl --install -d Ubuntu-24.04
   ```
2. **Restart** the computer when it asks.
3. Open **Ubuntu** from the Start menu. The first time, it asks you to choose a
   Linux **username and password**. Remember the password: setup asks for it.

From now on, type the commands below in the **Ubuntu** window.

## 1. Get the project

**Option A: download the ZIP.** On the GitHub page click **Code → Download ZIP**.
Then, in Ubuntu:

- **On Linux:**
  ```bash
  sudo apt install -y unzip
  cd ~/Downloads
  unzip online-retail-store-main.zip
  cd online-retail-store-main
  ```
- **On Windows (WSL):** unzip it with Explorer (right-click → *Extract All*), then
  in Ubuntu go to that folder. Replace `YOUR_WINDOWS_NAME` with your Windows user
  folder name:
  ```bash
  cd "/mnt/c/Users/YOUR_WINDOWS_NAME/Downloads/online-retail-store-main/online-retail-store-main"
  ```
  (Explorer often makes a folder inside a folder with the same name; use the
  inner one, which contains `setup.sh`.)

**Option B: git.**
```bash
git clone https://github.com/dakshbansal-2417/online-retail-store.git
cd online-retail-store
```

## 2. Set everything up (one command)

```bash
bash setup.sh
```

It asks for your **Linux password** (the one from step 0, or your normal login
password on Linux), then installs and configures everything:
the compiler, MySQL, the database with demo data, the programs, and the web
pages in Apache. On Windows it first copies the project into your Linux home
folder (`~/online-retail-store-main`) and works there; it tells you the new path.

It ends with **Setup complete**.

## 3. Run it

```bash
./start.sh            # starts MySQL, Apache and the store server
./bin/ors_client      # the store: log in and use the menus
```

| Log in as | Password | What you can do |
|---|---|---|
| `admin` | `Admin@123` | products, stock, orders, customers, reports |
| `aarav`, `priya`, `rohan` | `Demo@1234` | shop, cart, pay, track orders |

Test payment details (no real money is involved; the gateway is simulated):

| Payment | Enter | Result |
|---|---|---|
| Card | `4111 1111 1111 1111`, expiry `12/30`, CVV `123` | approved |
| Card | `4000 0000 0002 0000` | declined |
| UPI | `anything@bank` | approved |
| UPI | `fail@bank` | declined |
| Cash on delivery | | paid when the admin marks it delivered |

**Web pages** (open in your normal browser, also on Windows):
- http://localhost/ors/: home page
- http://localhost/ors-cgi/catalog.cgi: product catalogue
- http://localhost/ors-cgi/reports.cgi: admin reports (log in with `admin` / `Admin@123`)

The web pages are read-only; shopping and checkout happen in `ors_client`.

## 4. Other useful commands

| Command | What it does |
|---|---|
| `./stop.sh` | stop the store server |
| `./start.sh -f` | run the server in this window so you can watch its log (Ctrl+C stops it) |
| `make test` | run the 67 automated tests (the server must be running) |
| `./bin/ors_loadtest -i 2 -n 20 -s 5 -a admin -w 'Admin@123'` | 20 buyers race for 5 items: exactly 5 orders succeed |
| `bash setup.sh --reset` | wipe the database and reload the demo data |

After restarting Windows or WSL, just open Ubuntu, `cd` into the project folder
and run `./start.sh` again.

## Problems?

| Message | Fix |
|---|---|
| `wsl: command not found` / WSL errors | Update Windows, then run step 0 again |
| `Cannot connect to the server` in the client | Run `./start.sh` first |
| `Permission denied` when running a script | Use `bash setup.sh` (or `bash start.sh`) instead of `./...` |
| Web page does not open | Run `./start.sh`, then try again; check `sudo service apache2 status` |
| Anything else | See [docs/INSTALLATION.md](docs/INSTALLATION.md), section 8 |
