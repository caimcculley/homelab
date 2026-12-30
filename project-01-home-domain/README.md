# Project 1: Home Active Directory lab

I built a working Windows Server 2025 Active Directory domain on a repurposed 2019 MacBook Pro, then joined a Windows 11 client to it. I then built out the directory: users and groups from a CSV, a password and lockout policy, and Group Policy for drive mapping and desktop restrictions. Everything runs in VMware Fusion Pro on a private lab network, so I can practice sysadmin work without touching a real environment.

## Goal

Stand up the core of a small company’s Windows environment from scratch: a domain controller running DNS and DHCP, plus a client that joins the domain and gets its address and name resolution from it.

## Environment

|Component|Details|
|-|-|
|Host|MacBook Pro 16-inch (2019), 6-core Intel i7, 16 GB RAM, macOS Tahoe, dedicated to the lab|
|Hypervisor|VMware Fusion Pro 26H2|
|Lab network|Custom NAT network vmnet2, 10.10.10.0/24, VMware DHCP off|
|DC01|Windows Server 2025 Standard, Server Core (no desktop), 2 vCPU, 4 GB RAM, static 10.10.10.10. Roles: AD DS, DNS, DHCP|
|CLIENT01|Windows 11 Enterprise, 2 vCPU, 4 GB RAM, vTPM, DHCP address from DC01. Runs the AD and Group Policy admin tools (RSAT) used to manage DC01|
|Domain|lab.internal (NetBIOS: LAB)|

![Lab network: internet, home router, MacBook Pro host, then vmnet2 with DC01 and CLIENT01](images/00-network-diagram.PNG)

## What I built

1. **Prepared the host.** I erased the Mac and updated it to macOS Tahoe. I turned on FileVault and the firewall, disabled sleep on power with `pmset`, and set the battery to optimized charging for always-on use. I skipped signing in with an Apple ID to keep personal data off the lab machine.
2. **Built an isolated lab network.** In Fusion I created a custom NAT network, vmnet2, on 10.10.10.0/24 with VMware’s DHCP turned off, so the domain controller hands out addresses the way it would in a real office.
3. **Installed and configured DC01.** I installed Windows Server 2025 as Server Core, renamed the server, set a static IP, and activated the evaluation within its 10-day window.
4. **Promoted it to a domain controller.** With PowerShell, I installed AD DS, DNS and DHCP and created the `lab.internal` forest. I then pointed DNS at itself with a forwarder to the NAT gateway, authorized DHCP in AD, and created a client scope (10.10.10.100 to .200) with router, DNS and domain options.
5. **Built and joined CLIENT01.** I installed Windows 11 Enterprise with a virtual TPM. I confirmed it got a DHCP lease and DNS from DC01, then joined it to the domain with `Add-Computer`.
6. **Verified and snapshotted.** I confirmed the domain with `Get-ADDomain`, external name resolution through the forwarder, and an active DHCP scope, then took snapshots of both VMs.

![AD DS, DNS and DHCP installed on DC01](images/01-dc01-roles.PNG)

![SConfig on DC01, showing Server Core joined to lab.internal](images/01b-sconfig.PNG)

![ipconfig on CLIENT01: DHCP lease from DC01, DNS 10.10.10.10](images/02-client-ipconfig.PNG)

## Part 2: Users, groups and Group Policy

With the domain running, I set it up the way a small company would. Because DC01 has no desktop, I did all of this from CLIENT01 with the Remote Server Administration Tools (RSAT) and PowerShell.

1. **Built an OU structure.** I created a top-level LAB OU with child OUs for Users, Computers, Groups, Admins and Service Accounts, so lab objects stay separate from the built-in containers.
2. **Created groups and users.** I made department groups (GRP-IT, GRP-HR and GRP-Finance) and created 9 fictional users from [a CSV](scripts/users.csv) with [a PowerShell script](scripts/New-LabUsers.ps1), setting each user’s department, title and group. The script here is a cleaned-up version of the one I ran.
3. **Separated admin accounts.** I use `cai` for everyday work, as a member of GRP-IT, and `cai.admin` only for admin tasks, as the only one of the two in Domain Admins, so a compromised daily account can’t change the domain.
4. **Set a password and lockout policy.** Passwords must be at least 12 characters and meet complexity rules, and an account locks for 15 minutes after 5 failed sign-ins.
5. **Created two Group Policy Objects.** *U - Map Finance Drive* maps F: to the `\\DC01\Finance` share. The GPO applies to everyone in the Users OU, and item-level targeting limits the drive to GRP-Finance. *U - Block Control Panel* blocks Control Panel and Settings for GRP-HR and GRP-Finance, using security filtering with Domain Computers kept on Read.
6. **Tested as real users.** I signed in to CLIENT01 as mlopez, anguyen and pshah, confirmed which policies applied with `gpresult /r`, checked the F: drive, and triggered a lockout on pshah with wrong passwords. The results matched the design: mlopez (GRP-Finance) got the F: drive and the Control Panel block, pshah (GRP-HR) got only the block, and anguyen (GRP-IT) got neither.

![LAB OU tree and users in Active Directory Users and Computers](images/03-ad-ou-tree.PNG)

![Users created from the CSV, with department and title](images/04-users-table.PNG)

![Both GPOs linked to the Users OU](images/05-gpo-links.PNG)

![gpresult as mlopez showing both GPOs applied](images/06-gpresult-mlopez.PNG)

![Finance (F:) mapped for mlopez](images/07-finance-drive.PNG)

![Control Panel blocked by Group Policy](images/08-control-panel-blocked.PNG)

![pshah locked out after 5 failed sign-ins](images/09-account-lockout.PNG)

## Problems and fixes

**1. Network settings wouldn’t apply.** My network configuration changes wouldn’t stick. I first worked through the usual causes: unlocking Fusion’s network settings, making sure no VMs were attached, and restarting Fusion’s network services with `vmnet-cli`. None of those fixed it. The real cause was the account I was using. Fusion’s Easy Install had signed me in by default to a local `admin` account it created, instead of the built-in Administrator account. Once I signed in as Administrator, the settings applied. Lesson: always check which account you’re working in before assuming a tool is broken. This turned out to be the same root cause as problem 2.

**2. Domain controller promotion failed its prerequisite check.** `Install-ADDSForest` failed with `Test.VerifyDcPromoCore.DCPromo.General.94`. The full message said the local Administrator account becomes the domain administrator, and it couldn’t be promoted as it was.

* **Cause:** Fusion’s Easy Install had created a separate `admin` account and left the built-in Administrator account with a blank password, which promotion won’t accept.
* **How I found it:** the error ID alone was generic, so I ran `Test-ADDSForestInstallation` to see the full message, then checked the account with `net user Administrator`.
* **Fix:** in SConfig, I set a strong password on the built-in Administrator account, enabled it, and signed in as Administrator. I confirmed `Password required` was `Yes` and reran the promotion, which succeeded.
* **Lesson:** I now skip Easy Install for Windows Server VMs, so I control the Administrator password from the start.

**3. The admin tools install failed with 0x8024402c.** Server Core has no GUI consoles, so I installed RSAT on CLIENT01 with `Add-WindowsCapability`. It failed with 0x8024402c, which means a server name couldn’t be resolved.

* **Cause:** CLIENT01 had cached an earlier failed DNS lookup and kept reusing it.
* **Fix:** `ipconfig /flushdns` on CLIENT01. The install worked on the next try.
* **Lesson:** a client can keep failing on a cached answer after DNS itself is working.

**4. CLIENT01 kept shutting down about once an hour.**

* **Cause:** the Windows 11 evaluation hadn’t been activated within its 10-day window. Unactivated evaluations shut themselves down hourly.
* **Fix:** with internet access working, I activated it with `slmgr /ato` and confirmed the expiration date with `slmgr /xpr`. I also checked DC01, which was already licensed.
* **Lesson:** check activation with `slmgr /dlv` right after building an evaluation VM.

**5. New users couldn’t sign in with the temporary password.**

* **Cause:** most likely, the starting password I typed when the script prompted for it didn’t meet the domain password policy. When that happens, New-ADUser can leave an account disabled with no password. I reset the accounts before confirming this.
* **Fix:** one PowerShell pipeline reset all 9 users at once. It read the new password with `Read-Host -AsSecureString` so it never showed on screen, then enabled and unlocked each account and required a password change at next sign-in. It skipped Administrator, cai and cai.admin.
* **Lesson:** verify a bulk job’s results, such as the Enabled and LockedOut columns, before testing.

**6. Finance users didn’t get the F: drive.**

* **Cause:** the drive map GPO pointed to `\\DC01\Finance`, but the share didn’t exist. I had set up the drive map without checking that the share was there.
* **Fix:** on DC01, I created the folder with `New-Item` and the share with `New-SmbShare`, giving GRP-Finance change access. After `gpupdate /force` and a fresh sign-in, F: appeared for mlopez.
* **Lesson:** when a mapped drive is missing, test the path directly with `dir \\DC01\Finance` before blaming Group Policy.

**7. CLIENT01 couldn’t find the domain after a restart.** After I shut both VMs down for snapshots, AD commands on CLIENT01 failed with “Unable to find a default server with Active Directory Web Services running.” `nltest /dsgetdc:lab.internal` returned error 1355, no such domain.

* **How I found it:** CLIENT01 had a valid lease and could ping DC01, but `Resolve-DnsName _ldap._tcp.dc._msdcs.lab.internal -Type SRV` said the name didn’t exist. The SRV records that clients use to find a domain controller were missing.
* **First fix:** on DC01, I confirmed it used itself for DNS (127.0.0.1), then restarted Netlogon and ran `nltest /dsregdns` and `ipconfig /registerdns` to re-register the records.
* **It came back a week later.** The event logs on DC01 pointed to a likely cause: after a restart, Netlogon started about 12 seconds before DNS was ready, and logged event 5774 when a record failed to register.
* **Lasting fix:** I added a startup task that runs `nltest /dsregdns` 3 minutes after boot, then restarted DC01 and confirmed CLIENT01 could find the domain.
* **Lesson:** re-registering the records fixed the symptom, not the cause. When a problem comes back, compare event times across logs before repeating the same fix.

## What I learned

* A domain controller’s DNS setup is the foundation. Clients must use the DC for DNS, and the DC forwards everything else outward. Get that wrong and domain joins fail.
* Running DHCP on the DC, instead of the hypervisor, mirrors a real office and makes scope options (router, DNS, domain) concrete.
* Convenience features like Easy Install can quietly create insecure defaults. Knowing which account will become the domain admin matters.
* When a PowerShell error ID is vague, a cmdlet’s test or verbose mode usually reveals the real cause.
* Snapshots before each milestone make it safe to experiment and quick to recover.
* Server Core works well as a domain controller when you manage it remotely. RSAT on a client gives the same consoles without a desktop on the server.
* GPO security filtering needs Domain Computers to keep Read on the policy, or the policy won’t apply at all.
* PowerShell bulk jobs can partly fail without stopping. Checking the results is part of the job.

## Next

* Project 2: turn the user-creation and bulk password-reset scripts into a PowerShell admin toolkit for onboarding and offboarding
* Rebuild DC01 from my notes and scripts before its evaluation expires in mid-June 2027

