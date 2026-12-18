# How to use Drop2Read

**English** · [Русский](GUIDE.ru.md)

Set up Drop2Read once, then send books straight from Finder, even when the Drop2Read window is closed.

[Installation](#install) · [Setup](#setup) · [Your first book](#send) · [Formats and limits](#files) · [App settings](#settings) · [Updates](#updates) · [Build from source](#build)

<a id="install"></a>
## Install Drop2Read

1. [Download Drop2Read for Mac](https://github.com/escapism-commits/Drop2Read/releases/download/v1.12.1/Drop2Read-1.12.1-224.dmg). You’ll need macOS 15 or later on a Mac with Apple silicon or an Intel processor.
2. Open the downloaded DMG and drag Drop2Read to **Applications**.
3. Eject the disk image and open Drop2Read from Applications.

If you’re updating, quit Drop2Read first and replace the old copy in the same folder. Keeping two copies can make the command appear twice in Finder.

<a id="launch"></a>
### If macOS blocks the app

Drop2Read is signed locally. Apple hasn’t notarized it.

If you downloaded Drop2Read from the [official GitHub release](https://github.com/escapism-commits/Drop2Read/releases/latest) and trust the file, try opening it once. Then go to **System Settings → Privacy & Security**. Under **Security**, find Drop2Read, click **Open Anyway**, and confirm.

<a id="setup"></a>
## Set up Drop2Read

The Setup Wizard opens the first time you launch Drop2Read. You’ll need two email addresses. Your **Kindle address** is where your books go. Your **sender address** is the account in Apple Mail on your Mac that you’ll send them from.

<a id="kindle"></a>
### 1. Enter your Kindle address

1. On your Kindle, open **All Settings → Your Account**.
2. Under **Send to Kindle Email**, find the address ending in `@kindle.com`.
3. Enter it in Drop2Read and click **Continue**.

If your Kindle menus are in Russian, go to **Все настройки → Ваша учётная запись** and look for **Адрес электронной почты Kindle**.

<a id="sender"></a>
### 2. Choose a sender

1. Click the sender field in Drop2Read and allow the app to control Mail. Drop2Read will load your email addresses automatically.
2. Choose the address you want to send books from. If the email address you use for your Kindle’s Amazon account is on the list, choose it to make the next step easier.
3. Click **Continue**.

#### If your email address isn’t listed

Choose **Add Sender Address**, then click **Open Mail**. Select your email provider and sign in. If the provider list doesn’t appear, choose **Mail → Add Account…** from the menu bar.

Return to Drop2Read. The app will look for the new address for up to 10 seconds. Select it when it appears.

#### If you’ve already added the account but the address is missing

Open **System Settings → Internet Accounts**. Select the account and make sure Mail is on. If it’s already on, quit and reopen Mail. Return to Drop2Read and click **Refresh list** if the address is still missing.

#### If Drop2Read can’t access Mail

Click **Automation** in Drop2Read or go to **System Settings → Privacy & Security → Automation**. Find Drop2Read, allow it to control Mail, then return to the app.

<a id="amazon"></a>
### 3. Check your address on Amazon

Kindle accepts books from approved senders. For this step, use the **sender address from Mail** shown next to the copy icon in Drop2Read.

1. Open [Personal Document Settings](https://www.amazon.com/hz/mycd/preferences/myx#/home/settings) and sign in to the Amazon account linked to your Kindle.
2. Look for your sender address in the **Approved Personal Document Email List**.
3. If it’s missing, copy the address from Drop2Read. On Amazon, click **Add a new e-mail address**, paste the address, and click **Add Address**.
4. Check that the address is now on the list. Return to Drop2Read and click **Sender approved**.

**If the link won’t open**, go to **Manage Your Content and Devices → Preferences → Personal Document Settings** on Amazon. If the page is blank, use the link shown next to the email address on your Kindle in [step 1](#kindle).

[Amazon’s guide to adding an approved sender](https://digprjsurvey.amazon.com/csad/help/node/GX9XLEVV8G4DB28H)

<a id="finder"></a>
### 4. Enable the Finder extension

1. In Drop2Read, click **Login Items & Extensions**. You can also find it under **System Settings → General**.
2. Click **ⓘ** next to **File Providers** and turn on **Drop2Read**.
3. Return to Drop2Read. Once the extension starts, click **Continue**.

**If Continue is still unavailable**, wait for Finder to finish copying or moving any files. Hold down ⌥ Option, right-click the Finder icon in the Dock, and choose **Relaunch**. Return to Drop2Read.

<a id="send"></a>
## Send your first book

When you see **Setup complete**, open Finder. Select one or more books, right-click the selection, and choose **Send to Kindle**. In the Russian version, the command is **Отправить в Kindle**.

If macOS asks for access to the folder containing your books, grant access. You may see this prompt again after an update.

Drop2Read creates an email in Apple Mail, attaches the files, and sends it in the background. You don’t need to open Mail or write the email yourself.

### If a book hasn’t appeared on your Kindle

**Sent** means Mail accepted the email for sending. It may take a little longer for the book to appear in your Kindle library.

1. Before sending again, check **Outbox** and **Sent** in Mail. If the email is still in Outbox, give it time to send.
2. Check that the [Kindle address](#kindle) in Drop2Read matches the one on your Kindle.
3. Make sure [Amazon has approved the sender address](#amazon) you chose.

If Mail accepted only some of the emails, check the attachments in the messages you’ve already sent. Select only the books you’re sure didn’t go through.

<a id="files"></a>
## Supported formats and limits

You can send EPUB, PDF, DOC, DOCX, TXT, RTF, HTML, HTM, JPEG, JPG, PNG, GIF, and BMP files.

Each email can carry up to **25 files** totaling up to **18 MB** (18,000,000 bytes). Select the entire batch in Finder. If it takes more than one email, the Finder menu shows how many you’ll need. Drop2Read splits the files across those emails automatically.

For example, if you select 30 books of 1 MB each, Drop2Read sends 18 books in the first email and 12 in the second.

**If the command is grayed out**, check every item you selected. A single file over 18 MB or in an unsupported format blocks the entire batch. Deselect it and try again. Also exclude folders, symbolic links, empty files, and files you can’t access.

**If the command is missing**, select a file first. Then check that the [Finder extension is running](#finder).

<a id="settings"></a>
## App settings

Open Drop2Read from Applications to change your settings. You can also click **Open settings** on the last screen of the Setup Wizard.

- **Add a Kindle.** Click the arrow in the **Kindle address** field, choose **Add**, enter the address, and click **Save**.
- **Switch Kindles or senders.** Select another address in the corresponding field. Drop2Read saves the change immediately. If you haven’t used this pair of addresses before, the app may ask you to check the sender on Amazon again.
- **Remove a Kindle address.** Click the × next to the address in the list and confirm. If you remove the last Kindle address, Drop2Read keeps your sender address.
- **Keep Mail open.** Turn off **Quit Mail after sending**. By default, Drop2Read quits Mail after a successful send, even if Mail was already open.
- **Change the language.** Choose English or Russian under **Language**. The next time you open the Finder shortcut menu, the command will appear in the new language. Your macOS language stays the same.
- **Run setup again.** Choose **Drop2Read → Open Setup Wizard…** from the menu bar. Your saved addresses stay in place.

### Get help

Open the [Telegram channel](https://t.me/its_too_much), tap the message icon, and tell the developer which step you’re stuck on. You can also [report a bug on GitHub](https://github.com/escapism-commits/Drop2Read/issues). Hide personal email addresses and book titles in any screenshots you share.

<a id="updates"></a>
## Updates

In-app updates are available from version 1.13.0. If you have 1.12.1 or earlier, [download 1.13.0 from GitHub](https://github.com/escapism-commits/Drop2Read/releases/latest) once it’s released and install it manually. After that, you can update from within Drop2Read.

Five seconds after the **Setup complete** screen appears, Drop2Read asks whether to check for updates automatically. If you quit sooner, it asks the next time you open settings or after your first successful send from Finder, once the **Sent** notification disappears.

- To check now, choose **Drop2Read → Check for Updates…**.
- To change your preference, turn **Drop2Read → Automatically Check for Updates** on or off. With automatic checks on, Drop2Read checks about once a day while in use, including when you send from Finder.

When a new version is available, click **Install Update**. Once the download finishes, click **Install and Relaunch**. Your saved addresses and settings will stay in place.

<a id="privacy"></a>
## Privacy

Drop2Read stores your settings and email addresses on your Mac. It temporarily saves file paths to pass your selection from Finder to the app. It doesn’t ask for your email or Amazon passwords, keep a history of books you send, or collect analytics.

Your files pass through your email provider’s servers and Amazon’s servers. Drop2Read uses Mail’s response when you send an email to display the **Sent** status. It doesn’t search your mailbox folders for delivery confirmations.

Sparkle checks GitHub Pages for a signed update feed and downloads installers from GitHub Releases. These requests include standard network and version information. Your email addresses and the names and contents of your books are not included.

<a id="build"></a>
## Build from source

You’ll need macOS 15 or later and Apple’s developer tools with Swift 6.1 or later. To install the tools, run `xcode-select --install`.

If Drop2Read isn’t already installed, open the project folder in Terminal and run the commands below. To test without installing the app, skip to [Automated tests](#tests).

```sh
mkdir -p "$HOME/Applications"
zsh ./build.sh "$HOME/Applications/Drop2Read.app"
open "$HOME/Applications/Drop2Read.app"
```

The build script won’t overwrite an existing copy.

<a id="tests"></a>
## Automated tests

Run either command from the project root.

```sh
zsh ./test.sh
zsh ./test.sh --build
```

The first command tests setup, address management, the Finder menu, how files are split across emails, and error handling. If Node.js is installed, it also tests the website.

The second runs the same tests, builds the app in a temporary directory, and checks the code signature, both processor architectures, and the installer background. It also checks the DMG if you’ve installed the dependencies in `Packaging/requirements.txt`.

The tests use temporary files and don’t send email. To check delivery to your Kindle, [send your first book](#send) manually.

When changing functionality, include a test in the same change. The `build.sh` script runs the tests before building and stops if a test fails.

## Create a disk image for distribution

To create a DMG, you’ll need Python 3 and the two libraries listed in `Packaging/requirements.txt`. Run the following commands in zsh from the project root. The temporary directory is removed after the build.

```sh
(
  set -e
  work="$(mktemp -d)"
  trap 'rm -rf -- "$work"' EXIT
  python3 -m venv "$work/env"
  source "$work/env/bin/activate"
  python3 -m pip install -r Packaging/requirements.txt
  zsh ./build.sh "$work/Drop2Read.app"
  zsh Packaging/dmg.sh "$work/Drop2Read.app" "$PWD/Drop2Read-1.12.1-224.dmg"
)
```

## License

Drop2Read is licensed under the [GNU General Public License, version 3](LICENSE) (GPL-3.0-only). When distributing builds, provide the corresponding source code under the terms of the license. Drop2Read is an independent project. Amazon does not publish or endorse it.
