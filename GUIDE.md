# How to use Drop2Read

**English** · [Русский](GUIDE.ru.md)

Set up Drop2Read once, then send books straight from Finder, even when the Drop2Read window is closed.

[Installation](#install) · [Setup](#setup) · [Gmail](#gmail) · [Apple Mail](#mail) · [Your first book](#send) · [Formats and limits](#files) · [App settings](#settings) · [Updates](#updates) · [Privacy](#privacy) · [Build from source](#build)

<a id="install"></a>
## Install Drop2Read

1. [Download Drop2Read for Mac](https://github.com/escapism-commits/Drop2Read/releases/download/v1.13.0/Drop2Read-1.13.0-229.dmg). You’ll need macOS 15 or later on a Mac with Apple silicon or an Intel processor.
2. Open the downloaded .dmg file and drag Drop2Read to **Applications**.
3. Eject the disk image and open Drop2Read from Applications.

If you’re updating, quit Drop2Read first and replace the old copy in the same folder. Keeping two copies can make the command appear twice in Finder.

<a id="launch"></a>
### If macOS blocks the app

Drop2Read is signed locally. Apple hasn’t notarized it.

If you downloaded Drop2Read from the [official GitHub release](https://github.com/escapism-commits/Drop2Read/releases/latest) and trust the file, try opening it once. Then go to **System Settings → Privacy & Security**. Under **Security**, find Drop2Read, click **Open Anyway**, and confirm.

<a id="setup"></a>
## Set up Drop2Read

The Setup Wizard opens the first time you launch Drop2Read. You’ll need two addresses. Your **Kindle address** is where the books go. Your **sender address** is the account you send them from. It can be different from the one you use to sign in to Amazon.

<a id="kindle"></a>
### 1. Enter your Kindle address

1. On your Kindle, open **All Settings → Your Account**.
2. Under **Send to Kindle Email**, find the address ending in `@kindle.com`.
3. Enter it in Drop2Read and click **Continue**.

If your Kindle menus are in Russian, go to **Все настройки → Ваша учётная запись** and look for **Адрес электронной почты Kindle**.

<a id="sender"></a>
### 2. Choose a sender

In version 1.14.0, you can [connect Gmail directly](#gmail) or [use Apple Mail](#mail). Both methods support individual books and whole collections. If you have version 1.13.0, you can [update the app](#updates) or keep using Apple Mail.

<a id="gmail"></a>
#### Gmail

1. Click **Gmail**. In your browser, choose the Google account you want to send books from.
2. If Google shows **Send email on your behalf**, make sure the box next to it is checked. Click **Continue**.
3. When you see “Return to Drop2Read”, you can close the tab. In Drop2Read, check the address under **Gmail** and look for **Connected**, then click **Continue**.

**Missed the checkbox?** Click **Try again** in the “Permission not granted” dialog and check the box on Google’s page. If you closed the browser tab by accident, click **Gmail** again. If you see a list of addresses, choose **Add Gmail account**.

<a id="mail"></a>
#### Other email

1. Click **Other email**. If macOS asks, allow Drop2Read to control Mail so it can list your addresses and send books through Apple Mail.
2. Choose an address. To add a new one, click **Add an account in Mail**. If Mail opens directly, choose **Mail → Add Account…** from the menu bar and sign in.
3. Return to Drop2Read. Once the address appears, check that it’s selected and click **Continue**.

**Can’t find the account?** Click **New address missing?** under **Other email**. Go to **System Settings → Internet Accounts** and make sure Mail is on for that account. Syncing may take a moment. Return to Drop2Read and click **Refresh list**. If the address still doesn’t appear, restart Mail.

**Can’t access Mail?** Go to **System Settings → Privacy & Security → Automation**. Find Drop2Read and allow it to control Mail.

<a id="amazon"></a>
### 3. Check your address on Amazon

Kindle accepts books from approved senders. For this step, use the **sender address you chose in step 2** shown next to the copy icon in Drop2Read.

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

**If the extension doesn’t start**, go back to **File Providers**, turn Drop2Read off and back on, then return to the wizard.

<a id="send"></a>
## Send your first book

When you see **Setup complete**, open Finder. Select one or more books, right-click the selection, and choose **Send to Kindle**. In the Russian version, the command is **Отправить в Kindle**.

If macOS asks for access to the folder containing your books, grant access. You may see this prompt again after an update.

Drop2Read attaches the books to an email and sends it in the background. When you connect Gmail directly, Apple Mail can stay closed.

### If a book hasn’t appeared on your Kindle

**Sent** means Gmail or Apple Mail accepted the emails for sending. Amazon may need a little more time to add the books to your library.

1. For Gmail, check **Sent**. For Apple Mail, check **Outbox** and **Sent**. If an email is still in Outbox, give it time to send.
2. Check that the [Kindle address](#kindle) matches the one on your device and that your sender is on [Amazon’s approved list](#amazon).
3. Connect your Kindle to the internet and sync your library.

If sending stops partway through, check the attachments in your sent emails. For example, if Gmail confirmed one of three emails, some books may already be on their way. Resend only the books you’re sure weren’t sent.

If Gmail access has expired, [reconnect the account](#gmail). If your sender address is no longer in Apple Mail, choose a different one in Drop2Read settings.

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
- **Add a sender.** Click **Sender address → Add Sender Address** and choose [how to connect](#sender). You can switch between connected Gmail accounts without signing in again while access remains valid.
- **Choose a sending method.** The same address can appear twice. The Google icon means Gmail API and the envelope means Apple Mail. A checkmark shows the current selection.
- **Drop2Read sending sound.** When you send directly through Gmail, a short sound plays as sending starts. Delivery to your Kindle may take longer.
- **Quit Mail after sending.** By default, Drop2Read asks Apple Mail to quit after a successful send, even if you already had it open. Turn this off to keep Mail open.
- **Change the language.** Choose English or Russian under **Language**. The next time you open the Finder shortcut menu, the command will appear in the new language. Your macOS language stays the same.
- **Run setup again.** Choose **Drop2Read → Open Setup Wizard…** from the menu bar. Your saved addresses stay in place.

The sound setting applies to Gmail and the quit setting applies to Mail. The inactive switch keeps its saved position.

### Get help

Open the [Telegram channel](https://t.me/its_too_much), tap the message icon, and tell the developer which step you’re stuck on. You can also [report a bug on GitHub](https://github.com/escapism-commits/Drop2Read/issues). Hide personal email addresses and book titles in any screenshots you share.

<a id="updates"></a>
## Updates

If you have 1.13.0 or later, choose **Drop2Read → Check for Updates…**. For 1.12.1 or earlier, [download the latest version from GitHub](https://github.com/escapism-commits/Drop2Read/releases/latest) and [install it manually](#install). After updating, you can keep using Apple Mail or [add Gmail](#settings).

Five seconds after the **Setup complete** screen appears, Drop2Read asks whether to check for updates automatically. If you quit sooner, it asks the next time you open settings or after your first successful send from Finder, once the **Sent** notification disappears.

To change your preference, turn **Drop2Read → Automatically Check for Updates** on or off. With automatic checks on, Drop2Read checks about once a day while in use, including when you send from Finder.

When a new version is available, click **Install Update**. Once the download finishes, click **Install and Relaunch**. Your saved addresses and settings will stay in place.

<a id="privacy"></a>
## Privacy

Drop2Read stores your settings and email addresses on your Mac. It temporarily saves file paths to pass your selection from Finder to the app. It doesn’t keep a sending history or collect in-app analytics.

When you connect Gmail, you sign in on Google’s website in your browser. Drop2Read receives your email address and requests permission to **send email on your behalf**. This permission doesn’t allow the app to read your emails. Drop2Read stores a token for each account in macOS Keychain. You can use Apple Mail without connecting Gmail to Drop2Read.

The files you select pass through your email provider and Amazon. The developer doesn’t receive copies of your books. [Privacy Policy](https://drop2read.ru/en/privacy/) · [Disconnect Gmail and delete your data](https://drop2read.ru/en/privacy/#delete)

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

Local builds use Apple Mail by default. To enable direct Gmail sending, enable the Gmail API in your Google Cloud project and create a **Desktop app** OAuth client. Before building, set the `DROP2READ_GOOGLE_DESKTOP_JSON` environment variable to the path of the downloaded JSON file. Keep it outside the repository. The build script copies it into the app bundle, so keep builds with your personal configuration private.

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
  zsh Packaging/dmg.sh "$work/Drop2Read.app" "$PWD/Drop2Read-1.14.0-289.dmg"
)
```

## License

Drop2Read is licensed under the [GNU General Public License, version 3](LICENSE) (GPL-3.0-only). When distributing builds, provide the corresponding source code under the terms of the license. Drop2Read is an independent project. Amazon does not publish or endorse it.
