# DiGi Node — Releasing a Version

What the owner needs and does to release a new version of DiGi Node. A release is made **only when the owner asks for it**. The owner can do every step alone, without an AI agent: each one is a script or an edit of a file. An agent or a colleague may prepare it, but only the owner signs it.

> **This file is public.** Never add a passphrase, a password, a server address or login, or where a stick is kept.

## When to release
- There is something new to ship.
- **.NET 10 got a security fix.** DiGi Node carries its own copy of .NET, which Windows does not update. In a trial such an update was 8.3 MB for each computer.

## Once, before the first release
1. Make the two release keys: [DiGi Node - Release Keys](DiGi%20Node%20-%20Release%20Keys.md).
2. Build both public keys into the program: in `DiGi.Node.UI\DiGi.Node.UI\Query\ReleasePackageKeys.cs` replace the `TODO [NodeReleaseKey]` line and the `return [];` below it with the two printed lines, and commit:

   ```csharp
   return
   [
       new PackageKey("release-2027-a", "MFkw..."),
       new PackageKey("release-2027-b", "MFkw..."),
   ];
   ```

3. Prepare the release folder on the server, as described next.

### The release folder on the server
The files belong on the server that runs the **web API** (`DiGi.WebAPI.WindowsService`), not on the one with the websites. There is no fixed place: `Node.json` names the folder.

1. Deploy the current `DiGi.Node.WebAPI` to the server.
2. Create a folder on the server **outside** the folder of the service, so that a deploy does not touch it, for example `D:\NodeReleases`.
3. Let the account that runs the service read it.
4. In `extensions\node\Node.json` of the service set the folder, with double backslashes:

   ```json
   "ReleasesDirectory": "D:\\NodeReleases",
   ```

   The service reads the file again by itself; it needs no restart. With `null` there are no releases, and their addresses answer 404.
5. **Make the same change on the build computer, or the next deploy undoes it:** copy `DiGi.Node\files\Node.json` to `DiGi.Node\user files\Node.json`, if it is not there yet, and set the folder in the copy. The build takes this copy instead of the standard file, and Git ignores it.
   From then on make every change of `Node.json` in this copy too, because a deploy replaces the file on the server.

### Switch DiGi Node on
`"Enabled"` in the same `Node.json` is the main switch of DiGi Node on the server. **The standard file has `false`.**

| `Enabled` | Installer and update files | Connecting machines, running jobs |
|---|---|---|
| `false` | can be downloaded | refused with 503 |
| `true` | can be downloaded | work |

1. To go live, set `"Enabled": true` in `DiGi.Node\user files\Node.json` on the build computer, then build and deploy.
2. To stop DiGi Node at once, set `false` in `extensions\node\Node.json` on the server. The service reads it by itself, without a restart. Set it in the copy on the build computer too, or the next deploy switches DiGi Node on again.
3. If it was switched on only on the server, set `true` in the copy before the next deploy, or that deploy switches it off.

### Set the oldest Windows allowed
`"MinimumWindowsBuild"` in the same `Node.json` is the oldest Windows 11 build that gets jobs. A computer below it stays connected, but shows as "Windows too old" and gets no jobs. The standard file has `null`: no limit.

The rule: the oldest build that Microsoft still updates for **Home and Pro**.

1. Open [Microsoft's release information of Windows 11](https://learn.microsoft.com/en-us/windows/release-health/windows11-release-information).
2. In the table of the current versions, find the oldest one whose updates for Home and Pro have not ended.
3. Take the first part of its build number, for example `26200` of `26200.10253`, and set it in `DiGi.Node\user files\Node.json`, without quotation marks:

   ```json
   "MinimumWindowsBuild": 26200,
   ```

4. Build and deploy. To raise the limit without a deploy, change it in `extensions\node\Node.json` on the server too.

On 2026-12-22 the value was `26200` (version 25H2), whose updates for Home and Pro end on 2027-10-12. The limit sees only the build number, so it also stops Enterprise and Education computers with an older version that still gets updates.

### Choose who gets the operator alarms
`"OperatorUserIds"` in the same `Node.json` lists the DiGi accounts that get the alarms of the service in their notification bell, for example when the server had to ignore a wrong minimum version. It gives no other rights. The standard file has an empty list: the alarms are then only stored and written to the log of the server.

1. The list takes the **account id**, a whole number, not the e-mail address. Read it in the production user database, because the ids of a development database can differ. This query changes nothing:

   ```sql
   SELECT id, email FROM users ORDER BY id;
   ```

2. Set the ids in `DiGi.Node\user files\Node.json`, separated by commas. The numbers here are examples:

   ```json
   "OperatorUserIds": [1, 2],
   ```

3. Build and deploy. Never write real ids or e-mail addresses into this guide.

### Set the address for problem reports
`"ProblemReportAddress"` in the same `Node.json` is the e-mail address for **Report problem** in DiGi Node. The user sees the diagnostics first; then DiGi Node copies them and opens the user's own e-mail program with this address. Nothing is sent by itself. The standard file has `null`: the button then only copies the text.

1. Choose a mailbox that is read regularly and only by the operator: reports can contain names of computers and scripts. Every user with a connected DiGi Node can see the address, so do not take one that is used to sign in.
2. Set it in `DiGi.Node\user files\Node.json`. The address here is an example; the real one stays out of the public repositories:

   ```json
   "ProblemReportAddress": "support@example.com",
   ```

3. Build and deploy. Each DiGi Node gets the address from the server when it is connected.
4. Send a test message to the address, and check that it arrives.

Reports of **security holes** do not go there, but to GitHub's private vulnerability reporting, as `SECURITY.md` of the repositories says.

## Have ready
- The USB stick of the **current** key. The spare stays where it is.
- Its BitLocker password and its key passphrase.
- The build computer with PowerShell 7.4 or newer and the **newest .NET 10 SDK**.
- The folder `DiGi.Node.UI\releases\stable` of the last release: the small update package is made from it. The first release has none.
- A Windows 11 test computer, and access to the server.

## The steps
| | Who | What |
|---|---|---|
| 1 | Owner | Ask for the release and name its version |
| 2 | Preparer | Set the version, build, test and pack |
| 3 | **Owner** | Sign with the stick |
| 4 | Owner | Install the signed version on the test computer |
| 5 | Owner | Copy the files to the server |
| 6 | Preparer | Check what the server offers, and keep a backup |

Run the commands in the `Scripts` folder of `DiGi.Maintenance`.

### 1. Ask for the release
The version must be higher than the last one. An installed DiGi Node never goes back to an older version.

### 2. Prepare it
1. Set the version in `DiGi.Node.UI\Directory.Build.props` (`Major`, `Minor`, `Build`) and commit. Packing refuses uncommitted changes in `DiGi.Node` and `DiGi.Node.UI`.
2. Check that `MinimumWindowsBuild` is [still right](#set-the-oldest-windows-allowed).
3. Build everything:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File ".\BuildAll.ps1" -Summary
   ```

4. Pack:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File ".\PackNode.ps1"
   ```

5. Run the facts of the tray. They take several minutes, and those of the sandbox use the `publish` folder that packing has just written. If one fails, stop here:

   ```powershell
   dotnet test "..\..\DiGi.Test\DiGi.Node.UI.xUnit"
   ```

   If `DiGi.Node` changed, run `DiGi.Node.xUnit`, `DiGi.Node.PostgreSQL.xUnit` and `DiGi.Node.WebAPI.xUnit` the same way.

Whatever changes after packing needs a higher version: the same number cannot be packed twice.

### 3. Sign it (owner only)
1. Plug in the stick and unlock it.
2. Run this with the letter of the stick and the name of the key, and type the key passphrase:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodeRelease.ps1" -KeyFile "E:\release-2027-a.pem"
   ```

3. Remove the stick.

The script writes `release-index.json` and `release.json`. It refuses a key that installed programs do not trust.

### 4. Test it
Install the signed `DiGi.Node-win-Setup.exe` over the previous version on the test computer. Check that it starts, that the machine is still connected, and that the self-check of the sandbox passes.

### 5. Copy it to the server
Copy from `DiGi.Node.UI\releases\stable` into the [release folder of the server](#the-release-folder-on-the-server), without subfolders and without renaming a file, **in this order**:
1. the installer `DiGi.Node-win-Setup.exe`, over the old one, and the new packages (`.nupkg`); the older packages stay;
2. `release-index.json`;
3. `release.json`, always last: it makes the server tell every installed DiGi Node about the update.

This is done by hand until the script of [DiGi.Maintenance#24](https://github.com/DiGi-Organization/DiGi.Maintenance/issues/24) exists.

### 6. Afterwards
1. Check in a browser that <https://api.digiproject.uk/node/releases/current> shows the new version and that <https://api.digiproject.uk/node/releases/DiGi.Node-win-Setup.exe> downloads the installer.
2. Check that the download page shows the new version, and that a computer with the old version gets the update.
3. Back up `DiGi.Node.UI\releases\stable`. The next small update is made from it.

## If something stops
| What happens | What to do |
|---|---|
| Packing says that .NET is not the newest | Install the newest .NET 10 SDK, then build and pack again |
| Packing refuses the version | Choose one that is higher than the newest in `releases\stable` |
| Packing refuses uncommitted changes | Commit them first |
| Signing refuses the key | Use the stick of a key that both this version and the last release trust |
| The test fails | Do not copy anything. Fix it and release a **higher** version |
| The addresses of step 6 answer 404 | `ReleasesDirectory` is not set, a file is missing in the folder, or the server has no current `DiGi.Node.WebAPI` |
| The download works, but no machine can connect | `Enabled` is `false` in `Node.json` on the server |
| A connected computer shows "Windows too old" | Update Windows on it, or check `MinimumWindowsBuild` |
| A fault is found after the release | Release a higher version with the fix. Going back is not possible |

## More
- The full checklist and the reasons: [09 - Installer and Updates, §2.1](https://github.com/DiGi-Organization/DiGi.Node/blob/0.1.0/documentation/09%20-%20Installer%20and%20Updates.md#21-release-checklist)
- The scripts: [Scripts/README.md](../Scripts/README.md)
