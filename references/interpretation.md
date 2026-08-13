# Windows Boot Diagnostics: Interpretation Reference

Use this file when the main workflow needs deeper interpretation. Prefer Microsoft, the device manufacturer's, and the software vendor's official documentation when UI names or current support behavior may have changed.

## Event and metric map

| Evidence | Meaning | Common mistake |
|---|---|---|
| Diagnostics-Performance 100 | Windows startup summary | Reading an old event as the latest reboot |
| `Boot Duration` | Total Windows startup duration | Treating it as firmware-only time |
| `MainPathBootTime` | Main system path before the desktop is usable | Calling it post-login delay |
| `BootPostBootTime` | Windows work after the main path | Ignoring it when the user waits after seeing the desktop |
| Diagnostics-Performance 101 | Process recorded as unusually slow | Assuming it is the sole causal process |
| Diagnostics-Performance 108 | User policy / `PreShellInit` delay | Blaming a normal Run entry without policy evidence |
| Diagnostics-Performance 110 | Session Manager initialization delay | Editing boot configuration without evidence |
| System 7000 | Service failed to start | Hiding the error by disabling the service blindly |
| System 7009 | Service start/control timeout | Missing a real 30/45-second delay |
| Application 1000 | Application fault | Calling it a system crash |
| Application 1002 | Application hang | Calling it a blue screen |
| WER 1001 | Error report metadata and bucket | Treating a bucket name as root-cause proof |
| System 41 / 6008 | Unexpected restart or shutdown | Assuming every 41 is hardware failure |
| WHEA events | Hardware/firmware error evidence | Ignoring drivers, firmware, power, and thermals |
| Power-Troubleshooter | Wake-from-sleep evidence | Counting wake as a fresh boot |

## Full-reboot validation

Use timestamps, not only `LastBootUpTime`:

1. Find the newest `Kernel-General` 13 shutdown and 12 OS-start pair.
2. Confirm `EventLog` 6006/6005 around the same transition when present.
3. Check `Kernel-Boot` markers and whether a `Power-Troubleshooter` wake event is newer instead.
4. Require a Diagnostics-Performance 100 after the OS-start marker. If absent, label the comparison inconclusive.

Fast Startup, hibernation, sleep, and wake can create a user-visible “restart” impression without producing an equivalent complete boot measurement. If necessary, ask the user to use Start > Power > Restart, not sleep or lid close.

## Startup-source triage

Classify startup entries before changing them:

- **Security / identity**: Windows Security, smart-card, banking certificate, VPN, device encryption, and accessibility tools. Keep unless the user confirms they are unused.
- **Required work**: Google Drive, backup, accessibility, school/work clients, input tools, or a user's daily utility. Keep or tune rather than remove.
- **Convenience**: browser auto-launch, tray helpers, update notifiers, printer quick tools, Adobe launchers, and Logitech download helpers. Candidate for selective disablement.
- **Stale**: target missing, old version path, or product already uninstalled. Safe candidate for removing only the registration after recording it.

Do not infer whether a product is needed from its filename. Ask about the function, check the executable's publisher/path, and inspect recent use if available.

## Cross-device interpretation

`CDPSvc` is the system Connected Devices Platform service. `CDPUserSvc_<id>` is a per-user service and may be recreated at logon. `cbdhsvc_<id>` is the Clipboard User Service. `CrossDeviceService.exe` and `PhoneExperienceHost.exe` are user-facing cross-device/Phone Link components, but the platform also supports connected-device and clipboard scenarios. A stopped `CDPSvc` therefore does not prove that all cross-device processes are gone.

Recommended user-first order:

1. Unlink the phone in Phone Link.
2. Disable “Link to Windows” on the phone.
3. Set Phone Link background permission to Never.
4. Only then discuss per-user service changes, explicitly listing lost clipboard/nearby/connected-device behavior and recording rollback.

## Defender interpretation

Real-time protection and scheduled scans are different:

- Scheduled scan task state tells whether a scheduled scan can run.
- `MsMpEng.exe` and WdFilter events can still appear with scheduled scans disabled because on-access scanning, behavior monitoring, IOAV, cloud protection, and remediation remain active.
- A temporary manual test with real-time protection off should be treated as a security exception, not as a normal optimization. Tamper Protection may block programmatic changes; never circumvent it.

Prefer a narrowly scoped, reviewed project-folder exclusion only if the project is trusted and the user understands that newly introduced files in the folder will not receive the normal Defender scan. Never exclude Downloads, `%TEMP%`, a whole drive, or a cloud-sync root broadly.

## TPM interpretation

The TPM hardware and the Intel TPM Provisioning Service are separate:

- `Get-Tpm` reports the hardware's present/ready/enabled/activated state.
- The Intel service may perform provisioning/status checks through Intel CSME components.
- A service timeout plus TPM Event 17 is a repair signal, not a reason to disable TPM immediately.

Check, in order:

1. `Get-Tpm` status.
2. BitLocker/device encryption status and recovery-key availability.
3. Windows Hello or smart-card/certificate use.
4. OEM BIOS/UEFI and Intel CSME/Management Engine driver version.
5. TPM firmware/vendor notes and recent Windows Update changes.

Do not clear the TPM casually. Clearing can invalidate keys, require BitLocker recovery, and remove Windows Hello credentials.

## Additional details to check

- **Firmware vs Windows time**: If `MainPathBootTime` is small but the user waits before the Windows logo, inspect firmware/UEFI boot metrics, external USB devices, network boot, and BIOS settings. Do not use Windows Event 100 to claim firmware time.
- **Fast Startup state**: A shutdown followed by power-on may not equal Restart. Capture the path used by the user.
- **Disk health**: Check `HealthStatus`, operational status, free space, and queue length. Do not infer SSD health from free space alone.
- **Memory pressure**: Available memory, commit, pagefile activity, and top processes matter more than installed RAM alone.
- **Cloud sync**: A large initial sync can dominate post-boot load; confirm sync direction, offline files, mirrored folders, cache location, and whether “up to date” is reached.
- **Multiple security tools**: McAfee WebAdvisor or other security/browser components can add scanning and service hooks. Identify them before adding Defender exclusions or changing protection.
- **Update cleanup**: If component-store errors appear after a cumulative update, record them separately and recommend DISM/SFC or vendor-supported repair only after the user authorizes a repair action. Do not start repair commands during a simple startup audit.
- **Time correlation**: Use local time carefully; WER and event descriptions may show UTC. Convert before correlating a crash or update.
- **Repeatability**: One slow boot is not a trend. Compare at least two clean restarts when possible and avoid measuring while updates or a first-run sync are active.

## Authoritative references

- Microsoft Defender real-time protection and exclusions: https://support.microsoft.com/en-us/windows/security/threat-malware-protection/virus-and-threat-protection-in-the-windows-security-app
- Microsoft per-user services: https://learn.microsoft.com/en-us/windows/application-management/per-user-services-in-windows
- Microsoft TPM recommendations: https://learn.microsoft.com/en-us/windows/security/hardware-security/tpm/tpm-recommendations
- How Windows uses TPM: https://learn.microsoft.com/en-us/windows/security/hardware-security/tpm/how-windows-uses-the-tpm
- Google Drive desktop settings: https://support.google.com/drive/answer/13470231
- ASUS B5402FEA/B5402F BIOS and drivers: https://www.asus.com/us/supportonly/b5402fea/helpdesk_bios/
