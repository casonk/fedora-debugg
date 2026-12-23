# Changelog

All notable changes to `fedora-debugg` are documented here.

## Unreleased

- Fixed: the security tooling setup and initialization scripts now stop with a non-zero status when a package install, signature refresh or AIDE initialization fails, and a dry run on a host without an AIDE database succeeds.
- Fixed: a failed DNF blocker check (DNF missing or erroring) was treated as "no blockers" and the unattended upgrade went ahead; it now stops and is alerted as a failed upgrade.
- Fixed: DNF and RPM errors are redacted before being stored or alerted, and `ratings.jsonl` is now owner-only (an existing world-readable one is tightened on the next run).
- Added a GPU fan curve service (`scripts/install_gpu_fan.sh`, `scripts/fedora-debugg-gpu-fan`): holds the NVIDIA fans to a configurable curve that reaches 100% by 80 C, gives them back to the driver on any stop, and `--test` spins each fan up alone to find one that does not turn.
- The host updater logs every reboot rating to `ratings.jsonl`, with the package versions, advisories at every severity and any query errors, so requirements that could not be rated can be classified later.
- Routine reboots now wait two calendar days: only a Critical or Important advisory on a package that needs the reboot (or one that cannot be rated) reboots the same night. The alerts name those packages and the rating, and a routine requirement announces its planned date.
- Fixed: a reboot did not clear the recorded requirement, so its start date carried over to the next one and could trigger a false "overdue" alert or override the busy and load guards.
- Host updates now also check firmware: the root upgrade job records the BIOS version and `fwupdmgr get-updates`, and the notifier alerts when fwupd offers an update (never applied automatically).
- Added automatic host updates and scheduled reboots (`scripts/host_update.py`, `scripts/install_host_update.sh`, `config/clockwork/host-update-notify.toml.template`, `scripts/install_host_update_notify.sh`): a daily root timer applies dnf security updates (everything on Sundays) after the soname-blocker pre-check, a night-time timer reboots only when an update needs it and the host is idle (with a 6-hour cancellable grace period announced with full-path approve/cancel commands, a hold file and a 7-day override), and a user-level job alerts through shock-relay once per condition. Reboot safety accounts for ignition's PCR 7 TPM unlock; firmware is never applied automatically.
- Added the `ci-repair-agentic` authentication inventory (Phase A): exact discovery and repair operations mapped to the least-privilege credential for each.
- Added the portfolio-standard governance, continuity, and contributor baseline files.
