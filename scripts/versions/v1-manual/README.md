# Version 1 - Manual Hardening Script

- **Mode:** Manual execution (`sudo ./harden.sh 2222`)
- **Included:** Custom SSH port (`00-` drop-in), UFW rate-limiting, Fail2Ban (`systemd` backend), `sysctl` network hardening + ICMP ping block, `unattended-upgrades`, and post-run verification report.
