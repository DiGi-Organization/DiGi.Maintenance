# DiGi Node — Release Keys

How the owner makes the two release keys of DiGi Node, each on its own encrypted USB stick. The keys are made and used **by hand, by the owner only**: never by an AI agent, a build or a server.

> **This file is public.** Never add a passphrase, a password, a recovery key, the content of a `.pem` file, or where a stick is kept and by whom.

## Why there are release keys
DiGi Node installs updates and runs calculation packages on people's computers. A release key proves that these files come from the owner:
- the **private key** on the stick signs a release;
- the **public key** is built into every installed DiGi Node, which refuses files without a valid signature.

So somebody who breaks into the server still cannot send a false update. There are two keys, the current one and the next one, so that one lost stick does not end all updates.

## Before you start
- Two USB sticks. Small ones are enough. Copy anything you need off them first.
- Windows 11 Pro, for BitLocker, and PowerShell 7.4 or newer.
- A password manager, or paper kept in a safe place. There are four secrets, all different:

| | Stick 1 (`release-2027-a`) | Stick 2 (`release-2027-b`) |
|---|---|---|
| BitLocker password: unlocks the stick | one | another |
| Key passphrase, at least 16 characters: asked for at every signature | one | another |

The key names are examples. A name has small letters, digits and hyphens; the year in it is only a label, a key does not expire.

## 1. Encrypt the stick
1. Plug in the stick and note its letter in File Explorer, for example `E:`.
2. Right-click it and choose **Turn on BitLocker** (it may be under **Show more options**).
3. Choose a password to unlock the drive.
4. Save the recovery key somewhere other than the stick. It replaces a forgotten BitLocker password, but not a key passphrase.
5. If the stick was used before, choose **Encrypt entire drive**.
6. Wait until the encryption has finished.

## 2. Make the key
1. Open PowerShell in the `Scripts` folder of `DiGi.Maintenance`.
2. Run this with the letter of your stick:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File ".\NewNodeReleaseKey.ps1" -KeyId "release-2027-a" -Directory "E:\"
   ```

3. Type the key passphrase twice. Nothing is shown while you type.
4. Copy the printed line. It is the public half and no secret:

   ```
   new PackageKey("release-2027-a", "MFkw..."),
   ```

5. Eject the stick.

## 3. Make the second key
Repeat steps 1 and 2 with the second stick, new passwords and the name `release-2027-b`.

## 4. Store them
- Keep the two sticks in different places.
- Keep the passphrases apart from the sticks. **Nobody can restore a lost passphrase**, and without it the key is useless.
- Never copy a `.pem` file to a computer, a server, a cloud folder, an e-mail or a chat.
- Connect a stick only to sign, and remove it afterwards.

## 5. Build the public keys in
Both printed lines go into `DiGi.Node.UI/DiGi.Node.UI/Query/ReleasePackageKeys.cs`, before the first release. They may be sent in a chat and committed.

## If the script stops
Nothing is made when it stops. An existing key is never overwritten.

| Message | What to do |
|---|---|
| `There is no folder …` | Check the letter of the stick, and that it is unlocked |
| `… is a drive of this computer` | Use the letter of the USB stick, not of a drive that holds Windows or the repositories |
| `BitLocker does not protect …` | Finish step 1. Only if another program encrypts the stick, add `-DriveIsEncrypted` |
| `… exists already` | This stick already has a key of that name |
| `The two passphrases differ` or `… shorter than 16 characters` | Run the command again |

## When a key is replaced
There is no fixed date. Replace a key when its stick is lost, broken or stolen, its passphrase is forgotten, or somebody may have copied it:
1. Make a new key on another stick.
2. Build a release that trusts the remaining key and the new one, and no longer the old one.
3. If the old key signed the list of server keys, sign that list again with the remaining key first.
4. Sign the release with the **remaining** key, because installed programs already know it.

If a key was **stolen**, do this at once: every computer trusts it until it has installed that release. If **both** keys are lost, no installed DiGi Node accepts an update any more, and every user has to run a new installer.

## More
- Making and signing a release: [DiGi Node - Releasing a Version](DiGi%20Node%20-%20Releasing%20a%20Version.md)
- The rules behind the keys: [07 - Security, §5](https://github.com/DiGi-Organization/DiGi.Node/blob/0.1.0/documentation/07%20-%20Security.md#5-signing-and-key-management)
