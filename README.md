<p align="center">
  <img src="assets/Titanic-Passenger-Explorer.png" alt="Titanic Passenger Explorer icon" width="128">
</p>

# Titanic Passenger Explorer

Look up the 1,309 passengers of RMS Titanic: who they were, where they boarded and whether they survived.

![Version](https://img.shields.io/badge/version-v1.00-blue) ![Platform](https://img.shields.io/badge/platform-Windows-0078D6) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE) ![Licence](https://img.shields.io/badge/licence-MIT-green) ![Last commit](https://img.shields.io/github/last-commit/jason4bury/Titanic-Passenger-Explorer)

## ✨ Features

Titanic Passenger Explorer is a PowerShell/WPF tool for exploring the passenger list of RMS Titanic, which sank on 15 April 1912. The list of 1,309 passengers comes built in, so it works without the internet.

- **Every passenger**: name, class, age, where they boarded (Southampton, Cherbourg or Queenstown), ticket, fare, cabin, family aboard, home or destination, and what happened to them: the lifeboat they left in, or the body number if their body was recovered.
- **Find anyone**: find looks in names, tickets, cabins, homes, lifeboats and your notes; **Find my surname** shows just one family name, including married women listed under their maiden name. Each box has a Clear button.
- **Narrow it down**: by class, port or lifeboat (each with its survival rate), survived or lost, women or men, and age. Clear all puts everything back.
- **Only show people**: a separate set of ticks, each with a count: with a picture, body recovered, has a Wikipedia page, and cabin known. Tick several to see only people who fit them all, alongside everything else you've picked.
- **Passenger details**: the fare in pounds and in the old money of the time (pounds, shillings and pence), the date they boarded, everyone else on the same ticket, one click away, and a link to their Wikipedia page for the 110 well-known passengers who have one.
- **Stats**: who survived, drawn as bars: by class, women and men, age, class and sex together, and port. The stats follow whatever you've picked, so you can look at, say, third-class passengers from Queenstown.
- **My people**: star anyone (a relative, someone from your town), keep notes on them, saved as you type, and add a picture of them.
- **Photos**: 99 well-known passengers have a photo on Wikimedia Commons. The first time the app runs it fetches them in the background, one a second (about two minutes; whoever you pick goes first), with a **Loading pictures... 23 of 99** line and bar at the bottom of the window while it does, keeps a copy so they show straight away after that, and shows who took it, its licence and a link to its Commons page. Everyone else gets a plain outline unless you add your own picture.
- **Export and backups**: the people shown, everyone, or just your people as a spreadsheet; your stars, notes and pictures as one zip you can restore.
- **Light, dark or the same as Windows**, slim scroll bars, Help (F1) and About.

## 🖼️ Screenshots

![Titanic Passenger Explorer main window](docs/screenshots/main-window.png)

![Stats](docs/screenshots/stats.png)

## 📋 Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 (built into Windows) with .NET Framework 4.7.2 or later.
- No internet connection is needed. With one, the app can fetch passengers' photos from Wikimedia Commons (you can turn this off).

## 📦 Installation

1. Download `Titanic-Passenger-Explorer-v1.00.zip` from the [latest release](../../releases/latest) and unzip it wherever you like to keep it.
2. Double-click **Titanic Passenger Explorer.cmd** in the unzipped folder. It makes a **Titanic Passenger Explorer** shortcut there and in the Start menu, and starts the tool. From then on, use the shortcut, the Start menu or a pinned taskbar button.

Nothing is installed and no Windows settings are changed. The shortcut runs the script with PowerShell's execution policy bypassed for that run only.

**From the repo:** clone it and double-click **Start Titanic Passenger Explorer.cmd**.

### Why no exe

Home tools used to ship as PS2EXE exes, and antivirus programs (ESET among them) kept flagging those exes as generic trojans by mistake. A plain script and a shortcut give the same one-click start without the false alarms, and you can read exactly what runs.

### Build a release

Double-click **Build.cmd** in the repo folder. It reads `build.json`, checks every script for syntax errors and that `$script:AppVersion` matches the newest `CHANGELOG.md` entry, runs PSScriptAnalyzer if it's installed, copies the release files into `..\Builds\Titanic Passenger Explorer v<version>\`, zips that folder for the GitHub release, refreshes `..\Builds\Titanic Passenger Explorer.lnk` (what the Home Launcher starts) and scans the result with ESET's command-line scanner if it's installed.

## 🚀 Usage

1. Start Titanic Passenger Explorer (the shortcut, the Start menu, or **Titanic Passenger Explorer.cmd**).
2. Type a name in **Find**, or a family name in **Find my surname**.
3. Pick someone to see their details. Click a name under **Also on the same ticket** to go to that person.
4. Use **Narrow it down** and the list on the left to pick a class, port or lifeboat, and the tabs for survived or lost. Tick **Only show people** options such as **With a picture** or **Body recovered** to narrow it further.
5. Click **Stats** (Ctrl+T) to see who survived as bars, and **Show list** to go back.
6. Click the star on anyone you want to keep (or press Space), and write notes about them. They're in the **My people** tab.
7. Click **Add a picture...** in someone's details to give them your own picture; **Clear picture** takes it away again.

## ⚙️ Configuration

**Where settings live:** everything Titanic Passenger Explorer stores is in `%APPDATA%\Titanic Passenger Explorer\`. It stays on your PC and is never inside the repo or the `Builds\` folder, so rebuilding or updating can't touch it.

- `notes.json`: the people you've starred and your notes.
- `Pictures\`: copies of the pictures you've added (your own files are never changed).
- `Photos\`: the Wikimedia Commons photos already fetched, so they show without the internet next time.
- `settings.json`: the look, photos on or off, the sort order, list or stats, and where the window was.
- `Backups\`: what you had before a backup was put back.
- `Titanic Passenger Explorer.log`: anything that went wrong.

**Settings** has the look (Light, Dark or the same as Windows) and **Look up passengers' photos online**, which is on to start with.

**Privacy:** when photos are on, the app asks Wikidata and Wikimedia Commons for each passenger's photo that it doesn't have yet. All it sends is that person's Wikidata number (such as Q430672); nothing about you, your notes or your pictures leaves your PC. Turn the tick off and the app never goes online.

### Data credit

The passenger list is `data\titanic3.csv`, the **titanic3** data set: *Data obtained from http://hbiostat.org/data courtesy of the Vanderbilt University Department of Biostatistics.* It was put together by Thomas Cason from [Encyclopedia Titanica](https://www.encyclopedia-titanica.org/) as it stood in 1999, and is described in Simonoff, J. S. (1997), "The 'Unusual Episode' and a Second Statistics Course", *Journal of Statistics Education* 5(1).

- **It isn't covered by this repo's MIT licence.** The licence covers the app's own code and files only. hbiostat.org gives permission for anyone to use its data sets, with the credit above.
- **Passengers only:** the crew aren't in it, so the numbers here (1,309 people, 500 survivors) differ from the totals for everyone aboard.
- Some details are missing (263 ages, most cabins, many lifeboats), and researchers have corrected some since 1999. An age shown as "about" was an estimate in the list. Fares are for the whole ticket, so people sharing a ticket show the same fare.

**Photos:** `data\wikidata.json` links 1,066 passengers to their [Wikidata](https://www.wikidata.org/) entries, matched through the Encyclopedia Titanica numbers Wikidata keeps, and checked on name, sex and age. It also notes which of them have a Commons photo (99) and an English Wikipedia page (110), so the ticks work without the internet. Wikidata is CC0 (public domain). No photos are in the repo or the release: each one is fetched from Wikimedia Commons (a 330-pixel copy, one of its standard sizes) the first time the app runs, and keeps its own licence, shown under it with a link to its Commons page.

This app has no logos or film artwork, and isn't linked with Encyclopedia Titanica, Wikimedia, White Star Line or any Titanic film.

## 📝 Changelog

See [CHANGELOG.md](CHANGELOG.md).

## 📄 Licence

[MIT](LICENSE) for the app. Copyright (c) 2026 Jason Rhodes. The passenger list isn't covered by it: see [Data credit](#data-credit).

Created by Jason Rhodes, built with Claude (Anthropic).
