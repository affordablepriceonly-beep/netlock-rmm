NetLock RMM project copy
Created: 2026-11-30 09:37:07 UTC
Source VPS: 2.25.166.145

Contents:
  current-deployment/  live stack from /home/netlock
  old-deployment/      pre-rebuild install from /opt/NetLock-RMM.old-20261130-062734
  backup/              full pre-rebuild backup from /root/netlock-backup-20261130-062734
  nginx-rmm.conf       disabled nginx site from /etc/nginx/sites-available/rmm

Notes:
  - The live stack is defined by current-deployment/docker-compose.yml.
  - current-deployment/download-page/software/ holds the six public installer ZIPs.
  - The public link is https://remote.careersupportdesks.com/software/ and expires 2026-12-07 08:53 UTC.
  - This copy includes secrets and certificates; store it securely.

Update 2026-11-30 11:09 UTC:
- NetLock and the unrelated /opt/kit project now share ports 80/443 via nginx.
- nginx is the public front-end; NetLock Traefik listens only on 127.0.0.1:8081/8443.
- nginx-rmm.conf proxies remote.careersupportdesks.com to 127.0.0.1:8443.
- nginx-netlock-upgrade.conf provides websocket upgrade handling.
- nginx-ssl-remote/ contains the certbot cert for remote.careersupportdesks.com.
- Nightly backup: /var/backups/netlock, 03:15 UTC, 7-day retention.

Update 2026-11-30 11:11 UTC:
- Added NetLock watchdog timer (every minute) to restart Docker/NetLock if the unrelated project stops Docker.
- Watchdog recovery tested successfully in 58 seconds.
- Nginx front-end, certbot cert, and watchdog configs are included in nightly backups.
