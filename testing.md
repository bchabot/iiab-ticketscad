# Testing Guide for iiab-ticketscad

This document outlines the step-by-step verification and live testing checklist for the **`iiab-ticketscad`** extension on a target Internet-in-a-Box (IIAB) host (Raspberry Pi OS 64-bit, Debian 12 Bookworm, or Ubuntu 22.04/24.04).

---

## 1. Prerequisites Verification

Before executing tests, verify that the host environment satisfies the basic requirements:

```bash
# Verify 64-bit architecture
uname -m  # Expected: aarch64 or x86_64

# Verify IIAB core and runrole script
test -f /opt/iiab/iiab/runrole && echo "IIAB runrole OK"

# Verify local configuration file
test -f /etc/iiab/local_vars.yml && echo "local_vars.yml OK"

# Verify core services are installed
systemctl is-active nginx mariadb
php -v  # Expected: PHP 8.2 or later
```

## Repository Preflight (Optional, Run on the Development Host)

Before installing on a host, verify the installer script's shell syntax:

```bash
bash -n install.sh uninstall.sh
git diff --check
```

---

## 2. Test Phase 1: End-to-End Installation via `install.sh`

Execute the installer and verify linking and variable configuration:

```bash
cd /path/to/iiab-ticketscad
sudo ./install.sh
```

### Verification Criteria:
1. **Role Symlink:**
   ```bash
   ls -ld /opt/iiab/iiab/roles/ticketscad
   # Expected: /opt/iiab/iiab/roles/ticketscad -> /path/to/iiab-ticketscad/roles/ticketscad
   ```
2. **Upstream Git Worktree Cleanliness:**
   ```bash
   cd /opt/iiab/iiab
   git status --short
   # Expected: Clean working tree; roles/ticketscad is ignored via .git/info/exclude
   grep -q "roles/ticketscad" .git/info/exclude && echo "Upstream exclude rule OK"
   ```
3. **Local Variables Configured:**
   ```bash
   grep -E 'ticketscad_(install|enabled):' /etc/iiab/local_vars.yml
   # Expected:
   # ticketscad_install: True
   # ticketscad_enabled: True
   ```
4. **Ansible Playbook Result:**
   The `runrole ticketscad` execution should complete without failures (`failed=0`).

---

## 3. Test Phase 2: Database & Schema Verification

Validate the MariaDB provisioning and Tickets CAD database migration:

```bash
# 1. Verify database existence and permissions
sudo mariadb -e "SHOW DATABASES LIKE 'ticketscad';"
sudo mariadb -e "SELECT User, Host FROM mysql.user WHERE User='ticketscad';"

# 2. Verify auto-generated password file permissions
sudo ls -l /etc/iiab/ticketscad_db_password
# Expected: Mode 0600, owned by root:root

# 3. Test connecting with the ticketscad user and generated password
DB_PW=$(sudo cat /etc/iiab/ticketscad_db_password)
mariadb -u ticketscad -p"${DB_PW}" -e "USE ticketscad; SHOW TABLES;" | head -n 15

# 4. Run Tickets CAD built-in schema health check
sudo -u www-data php /opt/iiab/ticketscad/tools/check-health.php
```

---

## 4. Test Phase 3: NGINX Web Routing & Hardening Probes

Verify the web application endpoints and validate that security rules prevent unauthorized access to internal resources:

### 1. Functional Access:
```bash
# Root redirect check
curl -sI http://localhost/cad | grep -i "Location"
# Expected: Location: /cad/ (HTTP 301)

# Application home / login access
curl -sI http://localhost/cad/ | grep -E "HTTP/|Content-Type"
# Expected: HTTP/1.1 200 OK or 302 Found
```

### 2. Security Deny Rules Verification (All Must Return 403 or 404, Never 200):
```bash
# Test internal directory access
curl -s -o /dev/null -w "tools/ -> %{http_code}\n" http://localhost/cad/tools/
curl -s -o /dev/null -w "sql/ -> %{http_code}\n" http://localhost/cad/sql/
curl -s -o /dev/null -w "inc/db.php -> %{http_code}\n" http://localhost/cad/inc/db.php
curl -s -o /dev/null -w "backups/ -> %{http_code}\n" http://localhost/cad/backups/
curl -s -o /dev/null -w "coordination/ -> %{http_code}\n" http://localhost/cad/coordination/
curl -s -o /dev/null -w "keys/ -> %{http_code}\n" http://localhost/cad/keys/
curl -s -o /dev/null -w "specs/ -> %{http_code}\n" http://localhost/cad/specs/
curl -s -o /dev/null -w ".git/ -> %{http_code}\n" http://localhost/cad/.git/config
curl -s -o /dev/null -w "cache/zello-audio/ -> %{http_code}\n" http://localhost/cad/cache/zello-audio/

# Expected: All return 403 Forbidden
```

### 3. Allowed LoRa Bridge Download Verification:
```bash
# LoRa mesh bridge scripts must remain accessible for field radio clients
curl -sI http://localhost/cad/services/meshtastic/bridge_v2.py | grep -E "HTTP/|Content-Type"
# Expected: HTTP/1.1 200 OK, Content-Type: text/plain (if bridge_v2.py exists)
```

---

## 5. Test Phase 4: Systemd Background Job Service & Timer

Tickets CAD requires periodic background execution for incident timers, webhook retries, and maintenance.

```bash
# 1. Check timer status and schedule
sudo systemctl status ticketscad-jobs.timer
sudo systemctl list-timers | grep ticketscad

# 2. Check service unit definition
sudo systemctl cat ticketscad-jobs.service

# 3. Trigger a manual run of the service
sudo systemctl start ticketscad-jobs.service
sudo journalctl -u ticketscad-jobs.service -n 20 --no-pager

# 4. Verify CLI background job runner direct execution
sudo -u www-data php /opt/iiab/ticketscad/tools/run-scheduled-jobs.php --once
# Expected: Clean execution without fatal errors
```

---

## 6. Test Phase 5: Enable / Disable State Idempotency

Verify that toggling the role state cleanly disables and reenables services without removing data:

### Disable Test:
```bash
# In /etc/iiab/local_vars.yml, set:
sudo sed -i -E 's/^[[:space:]]*ticketscad_enabled:.*/ticketscad_enabled: False/' /etc/iiab/local_vars.yml

# Re-run installer
sudo ./install.sh

# Verify NGINX config is removed and timer is stopped
test ! -f /etc/nginx/conf.d/ticketscad-nginx.conf && echo "NGINX config cleanly removed"
sudo systemctl is-active ticketscad-jobs.timer || echo "Timer cleanly stopped"
```

### Re-Enable Test:
```bash
# Re-enable in local_vars.yml
sudo sed -i -E 's/^[[:space:]]*ticketscad_enabled:.*/ticketscad_enabled: True/' /etc/iiab/local_vars.yml

# Re-run installer
sudo ./install.sh

# Verify services restored
test -f /etc/nginx/conf.d/ticketscad-nginx.conf && echo "NGINX config restored"
sudo systemctl is-active ticketscad-jobs.timer && echo "Timer active"
```

---

## 7. Test Phase 6: Offline / Air-Gapped Bundling

To test air-gapped installation:

```bash
# 1. On an internet-connected workstation, clone and package Tickets CAD
git clone --depth 1 https://github.com/openises/TicketsCAD.git /tmp/TicketsCAD
tar -czf /tmp/ticketscad.tar.gz -C /tmp/TicketsCAD .

# 2. Copy the archive into this repository and configure local_vars.yml on the IIAB host
# From the IIAB host:
cp /tmp/ticketscad.tar.gz /path/to/iiab-ticketscad/roles/ticketscad/files/ticketscad.tar.gz
echo 'ticketscad_offline_archive: "ticketscad.tar.gz"' | sudo tee -a /etc/iiab/local_vars.yml

# 3. Verify the archive exists in the role before disconnecting
test -f roles/ticketscad/files/ticketscad.tar.gz

# 4. Disconnect networking or run this test in an air-gapped VM, then run the installer
sudo ./install.sh
# Expected: Extracts archive from files/ and completes successfully without internet access
```

---

## 8. Test Phase 7: Uninstallation

Test both the default purge and the data-preserving mode:

```bash
# Confirm help and syntax
sudo ./uninstall.sh --help
bash -n uninstall.sh

# Preserve data while removing the integration
sudo ./uninstall.sh --keep-data --yes
test -d /opt/iiab/ticketscad && echo "Application data preserved"
sudo mariadb -e "SHOW DATABASES LIKE 'ticketscad';" | grep ticketscad

# Restore or reinstall Tickets CAD, then verify complete removal
sudo ./install.sh
sudo ./uninstall.sh --yes

test ! -e /opt/iiab/iiab/roles/ticketscad && echo "Role symlink removed"
test ! -e /opt/iiab/ticketscad && echo "Application directory removed"
test ! -e /etc/nginx/conf.d/ticketscad-nginx.conf && echo "NGINX config removed"
test ! -e /etc/systemd/system/ticketscad-jobs.timer && echo "Systemd timer removed"
test ! -e /etc/iiab/ticketscad_db_password && echo "Database credential removed"
! grep -q '^[[:space:]]*ticketscad_' /etc/iiab/local_vars.yml && echo "Local variables removed"
! sudo mariadb -N -e "SHOW DATABASES LIKE 'ticketscad';" | grep -q ticketscad
```

After a complete purge, verify that all remaining references are absent:

```bash
grep -R 'ticketscad' /etc/iiab/iiab.ini /etc/iiab/iiab_state.yml 2>/dev/null && exit 1 || true
git -C /opt/iiab/iiab status --short
```

---

## 9. Summary Diagnostic Checklist

| Test Item | Command | Expected Result |
| :--- | :--- | :--- |
| **IIAB Symlink** | `ls -l /opt/iiab/iiab/roles/ticketscad` | Symlinked to extension |
| **Upstream Git Status** | `cd /opt/iiab/iiab && git status` | Working tree clean |
| **Database Connectivity** | `mariadb -u ticketscad -p... -e "STATUS;"` | Successful login |
| **Password File** | `ls -l /etc/iiab/ticketscad_db_password` | Mode 0600, root:root |
| **Web Endpoint** | `curl -sI http://localhost/cad/` | HTTP 200 or 302 |
| **Security Probes** | `curl -sI http://localhost/cad/tools/` | HTTP 403 Forbidden |
| **Job Timer** | `systemctl is-active ticketscad-jobs.timer` | `active` |
| **IIAB Service Index** | `grep '\[ticketscad\]' /etc/iiab/iiab.ini` | Found in registry |
