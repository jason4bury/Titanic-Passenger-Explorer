# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), with versions numbered
`<major>.<minor>` and a two-digit minor (v1.00, v1.01 ... v1.10) to match the release folder names.

## [Unreleased]

## [1.06] - 2026-12-27

### Changed
- **Help** has a new look, like Download Queue Board's: buttons along the top for each topic (Getting started, Finding people, My people and More), a big title for the page, headings in the app's colour, and lists with bullets and numbers so the steps are easier to follow. The wording is the same, just grouped into pages.

## [1.05] - 2026-12-26

### Changed
- Easier-to-see scrollbars in the light look: the scrollbar handle is darker, so it stands out from the page. The dark look is unchanged.

## [1.04] - 2026-12-26

### Changed
- Tidied the code: took out a leftover line in the passenger picture code that looked something up and never used it. Nothing you see changes.

## [1.03] - 2026-12-26

### Fixed
- If a saved photo note can't be read, the app now writes it in its log instead of hiding it.

### Changed
- Tidied the code: the few places where the app deliberately lets a small problem pass (for example when Windows has no light/dark setting to read) now say why. Nothing you see changes.

## [1.02] - 2026-12-26

### Changed
- **Photos**: if Wikimedia doesn't answer within 15 seconds, the app stops waiting for that photo and says so at the bottom of the window, instead of waiting for ever.

## [1.01] - 2026-12-25

### Changed
- **Help** now names every button: Star this passenger.

## [1.00] - 2026-12-07
First release.

### Added
- The 1,309 passengers of RMS Titanic built in (titanic3 from hbiostat.org, Vanderbilt University Department of Biostatistics): name, class, age, port, ticket, fare, cabin, family aboard, home or destination, lifeboat and body number. Passengers only, no crew.
- Find (names, tickets, cabins, places, lifeboats and your notes) and Find my surname (maiden names too), each with a Clear button.
- Narrow it down by class, port or lifeboat (each with its survival rate), survived or lost, women or men, and age; Clear all; sort by surname, class, age or fare.
- Only show people: a separate group of ticks with counts (with a picture, body recovered, has a Wikipedia page, cabin known) that combine with everything else; the whole left column scrolls as one.
- Passenger details: fate, boarding port and date, fare in pounds and in pounds, shillings and pence, cabin, family aboard, everyone else on the same ticket (click to go to them), and a Wikipedia link for the 110 passengers with a page.
- Stats: survival as bars by class, women and men, age, class and sex, and port, for whoever is picked (Ctrl+T).
- My people: stars and notes, saved as you type, and your own picture of anyone (copied into the app's folder).
- Photos from Wikimedia Commons for the 99 passengers who have one, found through Wikidata (1,066 passengers matched), fetched in the background one a second the first time the app runs (whoever you pick goes first; it waits and tries again if Wikimedia is busy) and kept for offline use, so they show in the list straight away, with a Loading pictures line and bar at the bottom of the window meanwhile; With a picture only counts photos that can be shown; with the photographer, licence and a link to the Commons page. A Settings tick turns it off.
- Export the people shown, everyone or your people as a spreadsheet; back up and restore your stars, notes and pictures.
- Light, dark or the same as Windows, slim scroll bars, Help (F1) and About.
