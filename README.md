# Czech Cards for Mac

Flashcards for English speakers learning Czech: the 10,000 most useful words, weighted toward government correspondence, job searching, law, business, technology, medicine, film and tennis.

Free: the 2,000 most common words, including every A1 and A2 word, with their phrases, plus every word and phrase in the Government and Job search drills. The rest of the 10,000 words and the other field drills are shown greyed out; they are part of Czech Cards Plus, sold in the App Store version for iPhone, iPad and Mac.

Requires macOS 14 Sonoma or later on an Apple silicon Mac.

## Download

1. Download `Czech-Cards-Installer.zip` from the [latest release](https://github.com/sizzlereal/czech-cards-mac/releases/latest).
2. Unzip it and double-click **Install Czech Cards**. It opens in Script Editor.
3. Press **▶ Run**. The app is copied into Applications and opens.

The app isn't notarized by Apple yet, so the installer also clears the download quarantine flag. Otherwise macOS would block the first open.

## Features

- **One card per word.** *být* is one word; its forms (jsem, jsi, je, byl…) are taught inside the card and tested with "pick the right form" questions in real sentences.
- **Almost no typing.** New word with photo, Czech → English and English → Czech multiple choice, listening, flip card, pick the form, phrase meaning both ways, build the sentence from tiles, formal vs. informal.
- **Your topics.** Drill Government or Job search for free, or Legal, Business, Technology, Medicine, Film or Tennis with Plus.
- **Phrases take over** from about 10% of cards at the start to about 45% after roughly 2,000 words.
- **Photos only when they're right:** the Czech and English Wikipedia articles must describe the same thing.
- **Learned means learned:** right in both directions, at least 3 times, over 7+ days.
- **Level** from Pre-A1 to C2, a placement test, and statistics by field, topic, part of speech and level.

Keyboard: **1–4** pick an answer, **Return** continue, **Space** flip a card.

## Build from source

Needs Xcode 26 (Swift 6).

```bash
App/package_app.sh               # builds "App/Czech Cards.app"
Installer/make-installer.sh      # builds Installer/build/Czech-Cards-Installer.zip
```

## Privacy

Your progress stays on your Mac, in `~/Library/Application Support/CzechCards/`. To find photos, the app sends the word being looked up to the public Wikipedia API. Nothing else leaves your Mac.

## Word data

The bundled word database (`data/czech.sqlite`) is built from:

- English Wiktionary via kaikki.org: meanings and word forms, CC BY-SA 4.0.
- Tatoeba: example sentence pairs, CC BY 2.0 FR.
- Czech National Corpus (ČNK) SYN2015 frequency lists: word ranking, CC BY-NC-SA 4.0.

Because of these licences, the word database may be shared only for non-commercial use, under the same terms, with credit to the sources above.

## Support

Offered as is, without formal support. More about the app: [eurodigitalpartners.com/apps/czechcards](https://www.eurodigitalpartners.com/apps/czechcards/).

© 2026 Euro Digital Partners, LLC. Created by Sean Patterson. App code: all rights reserved.
