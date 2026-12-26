<h1 align="center"><img src="docs/icon.png" width="42" align="absmiddle" alt=""> Drop2Read</h1>

<p align="center"><strong>English</strong> · <a href="README.ru.md">Русский</a></p>

<p align="center">
  <strong>Send books to your Kindle in two clicks.</strong><br>
  A fast alternative to Send&nbsp;to&nbsp;Kindle for&nbsp;macOS.<br>
  0.1&nbsp;seconds to a cozy evening.
</p>

<p align="center">
  <a href="https://github.com/escapism-commits/Drop2Read/releases/download/v1.14.0/Drop2Read-1.14.0-291.dmg"><img src=".github/media/download-en.svg" alt="Download for Mac" width="236"></a><br>
  <sub>Free · macOS 15+ · Apple silicon and Intel</sub>
</p>

![Select Emma.epub in Finder, right-click, and choose Send to Kindle. The book appears on the reader.](.github/media/finder-en.gif)

<div align="center">

[Website](https://drop2read.ru/en/?utm_source=github&utm_medium=referral&utm_campaign=readme&utm_content=en_website) · [Full guide](GUIDE.md) · [What’s new](https://github.com/escapism-commits/Drop2Read/releases/latest)

</div>

## How it works

Every Kindle has its own email address. Right-click a book in Finder and choose **Send to Kindle**. Drop2Read attaches the file to an email and sends it in the background. Once Amazon processes the email, the book appears in your library.

## Get started

1. **Install Drop2Read.** Open the downloaded .dmg file and drag Drop2Read to Applications.
2. **Set it up once.** Enter your Kindle address, choose a sender and add it to Amazon’s approved list. The Setup Wizard shows you how to enable the Finder extension.
3. **Send your first book.** Right-click the file in Finder and choose **Send to Kindle**. If macOS asks for access to the folder containing your books, grant access.

## Which email account can I use?

- **[Gmail](GUIDE.md#gmail).** Starting with version 1.14.0, you can connect Gmail directly. Drop2Read sends books through the Gmail API without opening Apple Mail.
- **[Other email](GUIDE.md#mail).** Choose an account from Apple Mail on your Mac, such as iCloud, Yahoo or Outlook.

You can connect multiple addresses and [switch between them](GUIDE.md#settings) in settings. If you already send books through Apple Mail, connecting Gmail is optional.

[If macOS blocks the app](GUIDE.md#launch) · [Updates](GUIDE.md#updates) · [FAQ](https://drop2read.ru/en/?utm_source=github&utm_medium=referral&utm_campaign=readme&utm_content=en_faq#faq)

## Sending several books at once?

Select them all in Finder. If they won’t fit in one email, the Finder menu shows how many emails it will take. Drop2Read splits the files across those emails automatically.

Each email can carry up to 25 files totaling up to 18 MB. Each file must be 18 MB or smaller.

[Supported formats](GUIDE.md#files) include EPUB, PDF, Word documents, and images.

## Need help?

[Report a bug on GitHub](https://github.com/escapism-commits/Drop2Read/issues) or open the [Telegram channel](https://t.me/its_too_much) and tap the message icon to contact the developer.

Drop2Read is free and open source under the [GPLv3](LICENSE). If it makes sending books easier for you, you can [support the developer on Boosty](https://boosty.to/its_too_much/donate).

[Building and testing](GUIDE.md#build) · [How your data is stored](GUIDE.md#privacy) · [Privacy Policy](https://drop2read.ru/en/privacy/)

Drop2Read is an independent project with no affiliation with Amazon.

[![Mac app downloads (.dmg)](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fescapism-commits%2FDrop2Read%2Frefs%2Fheads%2Fcodex%2Fdownload-stats%2Fdownloads.json&query=%24.downloads&label=App%20downloads&labelColor=354e3a&color=628152)](https://github.com/escapism-commits/Drop2Read/releases)
