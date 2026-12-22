# iiab-ticketscad

An out-of-tree **Internet-in-a-Box (IIAB)** extension repository that installs, configures, and manages **[Tickets CAD](https://github.com/openises/TicketsCAD)** (OpenISES Computer-Aided Dispatch) alongside IIAB's existing NGINX, PHP-FPM, and MariaDB stack.

---

## Overview

[Tickets CAD](https://github.com/openises/TicketsCAD) is a modern, open-source Computer-Aided Dispatch (CAD) system developed by Open ISES for emergency services, disaster response teams, volunteer fire/EMS agencies, and amateur radio emergency communications (ARES/RACES).

**`iiab-ticketscad`** packages Tickets CAD as a standalone Ansible role that integrates seamlessly with Internet-in-a-Box without modifying upstream `/opt/iiab/iiab` git tracking:
- **Zero upstream git pollution:** Installs via symlinking and registers itself in `/opt/iiab/iiab/.git/info/exclude`. Upstream `git status` and `git pull` remain 100% clean.
- **Native IIAB NGINX integration:** Drops a hardened configuration snippet into `/etc/nginx/conf.d/ticketscad-nginx.conf` that connects directly to IIAB's existing FastCGI PHP-FPM upstream pool.
- **Automatic credential generation:** Generates high-entropy MariaDB passwords on first run, stored with root-only read permissions (`/etc/iiab/ticketscad_db_password`, mode `0600`), preventing hardcoded default credentials.
- **Systemd background job timer:** Deploys a systemd service and timer (`ticketscad-jobs.timer`) that drives Tickets CAD's unified background runner (`tools/run-scheduled-jobs.php --once`).
- **Air-gapped & offline ready:** Supports packaging offline release archives directly into `roles/ticketscad/files/` for complete deployment without internet connectivity.
- **IIAB portal integration:** Registers Tickets CAD in `/etc/iiab/iiab.ini` and `/etc/iiab/iiab_state.yml` for Admin Console and menu visibility.

---

## Architecture

```
Internet-in-a-Box (IIAB) Host
├── /etc/nginx/server.conf
│   └── include /etc/nginx/conf.d/*.conf
│       └── ticketscad-nginx.conf  ────────►  /opt/iiab/ticketscad (Webroot)
│                                             ├── config.php
│                                             ├── tools/run-scheduled-jobs.php
│                                             └── uploads/, cache/, etc.
├── /etc/systemd/system/
│   ├── ticketscad-jobs.service   ────────►  Runs background jobs runner
│   └── ticketscad-jobs.timer     ────────►  Triggers service every minute
├── MariaDB Server
│   └── Database: ticketscad      ────────►  User: ticketscad (local unix socket)
└── /opt/iiab/iiab/roles/
    └── ticketscad (symlink)     ────────►  /path/to/iiab-ticketscad/roles/ticketscad
        (excluded in .git/info/exclude)
```

---

## Prerequisites

1. **Hardware & Operating System:**
   - 64-bit Linux architecture (`aarch64` / `x86_64`).
   - Raspberry Pi OS (64-bit Bookworm or Bullseye), Debian 12 / 11, or Ubuntu 22.04 / 24.04 LTS.
2. **Internet-in-a-Box (IIAB 8.0+):**
   - IIAB core must already be installed on the host.
   - Verify that `/opt/iiab/iiab/runrole` and `/etc/iiab/local_vars.yml` exist.
3. **Core Services:**
   - NGINX web server (`nginx_install: True`, `nginx_enabled: True`).
   - PHP-FPM with PHP 8.2 or later (`php-fpm`).
   - MariaDB server (`mysql_install: True`, `mysql_enabled: True`).
   - PHP CLI and FPM must use the same supported version. On systems whose default PHP is older than 8.2, configure IIAB's `php_version` to a version available from the host's package repositories.

---

## Quickstart Installation

0. **Install IIAB:**
    ```bash
    curl iiab.io/install.txt | bash
    ```
    ...and follow the instructions to set your server up.

1. **Clone this repository on your IIAB server:**
   ```bash
   git clone https://github.com/bchabot/iiab-ticketscad.git
   cd iiab-ticketscad
   ```

2. **(Optional) Configure custom settings:**
   To customize database names, credentials, or initial admin credentials, merge values from `vars/ticketscad_vars.yml` into `/etc/iiab/local_vars.yml`. If left unset, secure defaults and an auto-generated database password will be used.

3. **Run the installer:**
   ```bash
   sudo ./install.sh
   ```

4. **Access Tickets CAD:**
   Open your browser to:
   ```
   http://box/cad/
   ```
   *(or `http://<your-iiab-ip>/cad/`)*

---

## Repository Structure

```
iiab-ticketscad/
├── README.md                          # Comprehensive documentation
├── install.sh                         # Idempotent installer and runrole wrapper
├── testing.md                         # Target-host verification checklist
├── vars/
│   └── ticketscad_vars.yml            # Reference variables for /etc/iiab/local_vars.yml
└── roles/
    └── ticketscad/
        ├── defaults/
        │   └── main.yml               # Default role variables
        ├── files/
        │   └── .gitkeep               # Placeholder for offline tarballs (.tar.gz / .zip)
        ├── handlers/
        │   └── main.yml               # Handlers for nginx, php-fpm, systemd reload
        ├── tasks/
        │   ├── main.yml               # Role orchestrator (install, nginx, systemd, ini)
        │   └── install.yml            # Packages, repo fetch, DB setup, migrations, jobs
        └── templates/
            ├── config.php.j2          # Tickets CAD master configuration template
            ├── ticketscad-nginx.conf.j2  # Hardened NGINX location and FastCGI snippet
            ├── ticketscad-jobs.service.j2 # Systemd background service unit
            └── ticketscad-jobs.timer.j2   # Systemd background timer unit
```

---

## Configuration Variables

You can customize any of the following variables in `/etc/iiab/local_vars.yml`:

| Variable | Default | Description |
| :--- | :--- | :--- |
| `ticketscad_install` | `True` | Set to `True` to install or upgrade Tickets CAD |
| `ticketscad_enabled` | `True` | Set to `True` to enable NGINX location and background timer |
| `ticketscad_repo_url` | `https://github.com/openises/TicketsCAD.git` | Upstream Git repository URL |
| `ticketscad_version` | `main` | Git branch, commit SHA, or tag to deploy |
| `ticketscad_install_dir` | `/opt/iiab/ticketscad` | Filesystem destination for Tickets CAD |
| `ticketscad_web_path` | `/cad` | URL path under IIAB (`http://box/cad/`) |
| `ticketscad_base_url` | `""` | Optional public URL (e.g. `https://cad.example.org`) |
| `ticketscad_db_host` | `localhost` | MariaDB host |
| `ticketscad_db_name` | `ticketscad` | MariaDB database name |
| `ticketscad_db_user` | `ticketscad` | MariaDB user name |
| `ticketscad_db_password` | `""` | Database password (auto-generated if empty) |
| `ticketscad_db_prefix` | `""` | Optional Tickets CAD table prefix |
| `ticketscad_db_socket` | IIAB `mariadb_socket`, else `/run/mysqld/mysqld.sock` | MariaDB Unix socket used for provisioning |
| `ticketscad_offline_archive` | `""` | Filename of offline archive in `roles/ticketscad/files/` |
| `ticketscad_admin_user` | `""` | Bootstrap super-admin username (optional) |
| `ticketscad_admin_email` | `""` | Bootstrap super-admin email (optional) |
| `ticketscad_admin_password` | `""` | Bootstrap super-admin password (optional) |
| `ticketscad_fastcgi_pass` | `php` | NGINX FastCGI upstream name (IIAB default: `php`) |
| `ticketscad_debug` | `False` | Enable Tickets CAD PHP debug output |
| `ticketscad_php_fpm_service` | `""` | Override the PHP-FPM service name; IIAB's detected value is used when empty |

`ticketscad_repo_url` must be a repository URL, not a local Git remote name such as `origin`. If set to `origin`,
the installer warns and uses the default upstream URL instead.

When the initial admin password is generated by Tickets CAD, the installer saves it in
`/etc/iiab/ticketscad_admin_password` with root-only permissions.

---

## Database & Security Design

### Automatic High-Entropy Password Generation
If `ticketscad_db_password` is empty (`""`):
1. The role checks if `/etc/iiab/ticketscad_db_password` exists.
2. If absent, it automatically generates a 32-character random alphanumeric password and writes it to `/etc/iiab/ticketscad_db_password` with mode `0600` (owned by `root:root`).
3. If already present, it reads the saved password so repeated runs are 100% idempotent and never break database connectivity.

### Web Server Hardening
The generated `/etc/nginx/conf.d/ticketscad-nginx.conf` strictly enforces:
- **Prefix Isolation (`^~ /cad/`):** Prevents generic top-level regular expression locations from overriding security deny rules.
- **Internal Directories Blocked (403):** `/apache/`, `/backups/`, `/coordination/`, `/drafts/`, `/inc/`, `/keys/`, `/specs/`, `/sql/`, `/tests/`, `/tools/`, `/vendor/`.
- **Hidden Files Blocked:** All dotfiles (`.git`, `.env`, `.htaccess`), while allowing `/.well-known/` for ACME/SSL.
- **Upload Execution Blocked:** Denies PHP and script execution in user-writable directories (`uploads/` and `cache/`).
- **Zello Audio Guard:** Denies access to `cache/zello-audio/` in compliance with GHSA-x9x6-w4fg-pmcc.
- **LoRa Mesh Bridge Allowed:** Allows download of `services/meshtastic/*.py` and `services/meshcore/*.py` for field-deployed radio bridges while blocking other sensitive files in `services/`.

---

## Background Scheduled Jobs

Tickets CAD requires periodic background execution for scheduled incident activations, PAR (Personnel Accountability Report) timers, message routing, webhook retries, and database maintenance.

`iiab-ticketscad` implements this via native systemd units:
- **`ticketscad-jobs.service`**: Executes `php /opt/iiab/ticketscad/tools/run-scheduled-jobs.php --once` as user `www-data`.
- **`ticketscad-jobs.timer`**: Triggers the service every minute (`OnUnitActiveSec=1min`) with `Persistent=true`.

Check the timer status:
```bash
sudo systemctl status ticketscad-jobs.timer
```

View execution logs:
```bash
sudo journalctl -u ticketscad-jobs.service -n 50 --no-pager
```

Run jobs manually on demand:
```bash
sudo -u www-data php /opt/iiab/ticketscad/tools/run-scheduled-jobs.php --once
```

---

## Offline & Air-Gapped Deployment

For deployments in disaster recovery zones, remote stations, or air-gapped field networks:

1. **On an internet-connected workstation, create an offline archive:**
   ```bash
   git clone --depth 1 https://github.com/openises/TicketsCAD.git /tmp/TicketsCAD
   cd /tmp/TicketsCAD
   tar -czf /tmp/ticketscad.tar.gz .
   ```

2. **Copy the archive to the IIAB machine:**
   Place the tarball into:
   ```bash
   cp /tmp/ticketscad.tar.gz /path/to/iiab-ticketscad/roles/ticketscad/files/ticketscad.tar.gz
   ```

3. **Configure `/etc/iiab/local_vars.yml`:**
   ```yaml
   ticketscad_install: True
   ticketscad_enabled: True
   ticketscad_offline_archive: "ticketscad.tar.gz"
   ```

4. **Run the installer offline:**
   ```bash
   cd /path/to/iiab-ticketscad
   sudo ./install.sh
   ```
   Ansible detects the local archive and unpacks it directly without attempting network git operations.

---

## IIAB Portal & Admin Console Integration

During installation, the role automatically registers Tickets CAD in IIAB's service index:

- **`/etc/iiab/iiab.ini`:**
  ```ini
  [ticketscad]
  name = Tickets CAD
  description = "Tickets CAD - Computer-Aided Dispatch for Public Safety and Emergency Services"
  ticketscad_install = True
  ticketscad_enabled = True
  ticketscad_web_path = /cad
  ticketscad_url = /cad
  ```
- **`/etc/iiab/iiab_state.yml`:**
  ```yaml
  ticketscad_installed: True
  ```

### Adding Tickets CAD to the IIAB Web Menu
If your IIAB installation uses the web menu (`/library/www/html/common/menu.json` or `/etc/iiab/menu.json`), you can add a menu item pointing to `/cad/` with an emergency/dispatch icon.

---

## Initial Admin User Setup

If you did not provide `ticketscad_admin_user` in `local_vars.yml`, you can create your first super-admin account at any time using Tickets CAD's bootstrap utility:

```bash
sudo -u www-data php /opt/iiab/ticketscad/tools/create_admin.php \
    --username=admin \
    --email=admin@box.lan
```
The utility generates a secure temporary password and displays it on the terminal. Log in at `http://box/cad/login.php`.

---

## Troubleshooting & Diagnostics

### 1. In-App Diagnostics
Tickets CAD includes built-in diagnostic and health status endpoints:
- **System Health:** Navigate to **Settings → System Health** in the web interface, or run:
  ```bash
  sudo -u www-data php /opt/iiab/ticketscad/tools/check-health.php
  ```
- **Diagnostics Page:** Open `http://box/cad/diagnostics.php` while logged in as an administrator.

### 2. Verify NGINX Hardening & Web Exposure
Verify that internal directories are properly blocked (should return HTTP `403` or `404`, never `200`):
```bash
curl -s -o /dev/null -w "%{http_code}\n" http://localhost/cad/tools/
curl -s -o /dev/null -w "%{http_code}\n" http://localhost/cad/sql/
curl -s -o /dev/null -w "%{http_code}\n" http://localhost/cad/inc/db.php
curl -s -o /dev/null -w "%{http_code}\n" http://localhost/cad/.git/config
```

### 3. NGINX & PHP-FPM Logs
If you encounter 502 Bad Gateway errors:
- Check NGINX error logs:
  ```bash
  sudo tail -f /var/log/nginx/error.log
  ```
- Check PHP-FPM service status:
  ```bash
  sudo systemctl status php*-fpm
  ```
- Verify the FastCGI socket path matches `/run/php/php*-fpm.sock`.

### 4. Database Schema Re-Check & Upgrades
To safely re-run database migrations and verify schema integrity:
```bash
sudo -u www-data php /opt/iiab/ticketscad/tools/install_fresh.php --verbose
```

---

## Maintenance & Uninstallation

### Updating Tickets CAD
From the cloned extension repository, pull the role updates and reinstall Tickets CAD:
```bash
cd /path/to/iiab-ticketscad
git pull
sudo ./install.sh --reinstall
```

The `--reinstall` argument is forwarded by `install.sh` to `runrole ticketscad`; it forces the
role to re-run the upstream clone/update and database migration tasks.

To keep the application on a specific branch, tag, or commit, set `ticketscad_version` in
`/etc/iiab/local_vars.yml` before reinstalling.

Alternatively, from an IIAB checkout, run:
```bash
cd /opt/iiab/iiab
sudo ./runrole ticketscad --reinstall
```

### Disabling Tickets CAD
To disable the web endpoint and background timers without deleting data:
1. In `/etc/iiab/local_vars.yml`, set:
   ```yaml
   ticketscad_enabled: False
   ```
2. Run:
   ```bash
   cd /opt/iiab-ticketscad
   sudo ./install.sh
   ```
   This immediately removes `/etc/nginx/conf.d/ticketscad-nginx.conf`, stops `ticketscad-jobs.timer`, and reloads NGINX.

### Complete Removal
To completely remove the role and files:
```bash
# Stop and disable systemd timer
sudo systemctl disable --now ticketscad-jobs.timer 2>/dev/null || true
sudo rm -f /etc/systemd/system/ticketscad-jobs.*
sudo systemctl daemon-reload

# Remove NGINX config and webroot link
sudo rm -f /etc/nginx/conf.d/ticketscad-nginx.conf
sudo rm -f /library/www/html/cad
sudo systemctl reload nginx

# Remove application files and database (optional)
sudo rm -rf /opt/iiab/ticketscad
sudo rm -f /opt/iiab/iiab/roles/ticketscad
sudo rm -f /etc/iiab/ticketscad_db_password /etc/iiab/ticketscad_admin_password

# Drop the default database and accounts (only if this is intended):
sudo mariadb <<'SQL'
DROP DATABASE IF EXISTS ticketscad;
DROP USER IF EXISTS 'ticketscad'@'localhost';
DROP USER IF EXISTS 'ticketscad'@'127.0.0.1';
SQL
```

---

## License

This extension is licensed under the same terms as Internet-in-a-Box (GPL-2.0-or-later). Tickets CAD is licensed under GPL-2.0-only by Open ISES.
