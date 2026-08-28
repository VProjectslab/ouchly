# SOURCES — where every sound came from

Rule: a file does not enter Resources/Sounds/ without a row in one of these
tables. This is what keeps selling the app possible — a single sound with an
unclear licence would make that impossible.

Grades:
- **ours** — our own synthesis or our own voice recording. Clean, sellable.
- **CC0 / Public Domain** — free to use, commercial use included. Link required.
- **meme-rip** — cut from someone else's video. Personal use only,
  THE PACK MUST BE REBUILT BEFORE SELLING.

Processing is ours throughout: trimming, silence cleanup, fades, normalisation
to −1 dB (pipeline: download from Wikimedia Commons → ffmpeg). The synthesised
version of the cat pack was judged bad and replaced with real recordings on
2026-08-13; the generator stays in tools/make_sounds.py for future experiments.

## Pack: cat

Mixed sources, Wikimedia Commons and Freesound — the site is named per row.

| File | Source | Licence |
|---|---|---|
| lidOpen.wav | [Maullido de gata hembra joven.ogg](https://commons.wikimedia.org/wiki/File:Maullido_de_gata_hembra_joven.ogg) | CC0 |
| lidOpen_2.wav | [Meow of a Siamese cat - freemaster2.wav](https://commons.wikimedia.org/wiki/File:Meow_of_a_Siamese_cat_-_freemaster2.wav) | CC0 |
| lidClose.wav | [Meow of a pleading cat.oga](https://commons.wikimedia.org/wiki/File:Meow_of_a_pleading_cat.oga), 0.25–1.60s | Public Domain |
| lidClose_2.wav | same file, 9.40–11.35s | Public Domain |
| lidMove.wav | [Whiskers' purr edit.ogg](https://commons.wikimedia.org/wiki/File:Whiskers%27_purr_edit.ogg), 0.5–4.5s | Public Domain |
| lidMove_2.wav | [Purring cat.oga](https://commons.wikimedia.org/wiki/File:Purring_cat.oga), 1.0–4.5s | Public Domain |
| slapHard.wav | [Cat Yowl 5](https://freesound.org/people/HenKonen/sounds/682082/) — Freesound | CC0 |
| slapHard_2.wav | [Cat Hissing](https://freesound.org/people/aunrea/sounds/485952/) — Freesound | CC0 |
| powerConnected.wav | [Cat trills shortly (calm/quiet)](https://freesound.org/people/CatPhony/sounds/850103/) — Freesound, first trill | CC0 |
| powerConnected_2.wav | [Cat trills shortly (calm/quiet) #2](https://freesound.org/people/CatPhony/sounds/850104/) — Freesound | CC0 |
| powerDisconnected.wav | [GettingOutImpatient.ogg](https://commons.wikimedia.org/wiki/File:GettingOutImpatient.ogg) — Wikimedia Commons, 4.55–5.50s | Public Domain |

## Pack: meme

All from Freesound, all CC0, processing ours (trim / fades / normalisation).
Four to five variations per event; the engine picks one at random.

| Event | Files | Sources (freesound.org/people/…) |
|---|---|---|
| lidOpen | 2 | [430925](https://freesound.org/people/Higgs01/sounds/430925/) yippee, [397354](https://freesound.org/people/plasterbrain/sounds/397354/) tada |
| lidClose | 3 | [799579](https://freesound.org/people/randbsoundbites/sounds/799579/) disappointed sigh (replaced the earlier "bruh": a recognisable line ripped from someone's video, licence doubtful); [362206](https://freesound.org/people/TaranP/sounds/362206/) sad trombone, [711583](https://freesound.org/people/tommylee4200/sounds/711583/) nope |
| lidMove | 1 | [540790](https://freesound.org/people/magnuswaker/sounds/540790/) boing |
| slapHard | 4 | [802074](https://freesound.org/people/modusmogulus/sounds/802074/), [528732](https://freesound.org/people/qdo/sounds/528732/), [685023](https://freesound.org/people/fungusplatypus/sounds/685023/), [675997](https://freesound.org/people/craigsmith/sounds/675997/) |
| powerConnected | 3 | [547020](https://freesound.org/people/neopolitansixth/sounds/547020/) airhorn, [789219](https://freesound.org/people/modusmogulus/sounds/789219/) kaching, [649726](https://freesound.org/people/Duskbreaker/sounds/649726/) coin |
| powerDisconnected | 2 | [684930](https://freesound.org/people/TravieDoodle/sounds/684930/) womp womp, [348249](https://freesound.org/people/newagesoup/sounds/348249/) power down |

Spoken memes ("hell no" and friends) are in the backlog. Nothing like that
goes into a PUBLIC repository under any circumstances — local use only.

## Pack: door

All from Freesound, CC0, processing ours.

| Event | Sources |
|---|---|
| lidOpen (2) | [452605](https://freesound.org/people/kyles/sounds/452605/), [455324](https://freesound.org/people/rambler52/sounds/455324/) creaks |
| lidClose (2) | [406641](https://freesound.org/people/tlcolbe/sounds/406641/), [455541](https://freesound.org/people/TiesWijnen/sounds/455541/) slams |
| lidMove | [347945](https://freesound.org/people/grizzlypwn/sounds/347945/) hinge creak |
| slapSoft | [444860](https://freesound.org/people/sosTomato/sounds/444860/) single knock |
| slapHard | [625687](https://freesound.org/people/AUDACITIER/sounds/625687/) knock |
| powerConnected | [555016](https://freesound.org/people/oganesson/sounds/555016/) ding-dong |
| powerDisconnected | [398751](https://freesound.org/people/Anthousai/sounds/398751/) lock |

## Pack: spicy

Source — the FREE "Free Female NSFW Moan Sound Effect Pack" by
MagicalMysticVA (itch.io):
https://magicalmysticva.itch.io/free-female-moan-sound-effect-pack
Author's licence: "Sounds Can Be Used For Anything~! Personal & Commercial Use
Allowed~! [Credit is appreciated]".

**Credit (the author asks for it):** sounds by MagicalMysticVA —
https://magicalmysticva.itch.io

15 files; trimming, fades and normalisation are ours. NSFW — must be flagged
in the README and on the pack card.

**Metadata was stripped from every sound in the project**
(`ffmpeg -map_metadata -1`): the source tags carried the author's name, the
pack title and — in one file — a character name from someone else's franchise
together with NSFW wording. That file (`lidOpen_4`) was deleted outright and
its copy `petIdle` was rebuilt from a clean source.

> [!note] Promo cuts removed on 2026-08-14
> The pack originally included 12 files made from thirty-second promos of the
> same author's paid packs ("30 Second Sample"). Redistributing those is not
> allowed, so they were deleted and the rest renamed. All 15 remaining files come
> from the free pack only.


## Utility

| File | Origin | Licence |
|---|---|---|
| _ui/placeholder.wav | synthesised (the "tick-tick" preview for an event with no sound assigned) | ours |

## Pet Mode (petIdle)

Copies of files already listed above from the same packs (meow and trill from
cat, sighs from spicy, boing and coin from meme, creak from door) — no new
sources.

## Cat sprites

| File | Source | Licence |
|---|---|---|
| Sprites/cat.png | [2D Pixel Art Cat Sprites](https://elthen.itch.io/2d-pixel-art-cat-sprites) — Elthen's Pixel Art Shop, itch.io | "Feel free to use the sprites in commercial/non-commercial projects", credit appreciated |

**Credit:** cat sprites by Elthen — https://elthen.itch.io

Ten 32×32 animations (sitting ×2, washing ×2, walking, running, sleeping,
pawing, jumping, scared). The row layout was read out of the file itself,
not guessed.

Note: the sprite sheet is NOT redistributed in this repository — the author's
licence forbids redistribution even of modified files. build.sh explains where
to download it.

## Demo video assets

| File | Source | Licence |
|---|---|---|
| hand graphics in the demo clip | [Twemoji](https://github.com/jdecked/twemoji) 🤚 U+1F91A, 🫳 U+1FAF3 | CC-BY 4.0 |

**Credit:** hand graphics from Twemoji, © Twitter Inc. and other contributors,
CC-BY 4.0. Kept alongside the composition in the video project, not in the app
bundle.
