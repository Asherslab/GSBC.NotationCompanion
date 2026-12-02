# GSBC.NotationCompanion

Shows hymn notation (treble and bass staves, with the verse's lyrics) on the front screens. It follows
ProPresenter's live slide and sends the music back to ProPresenter as an **NDI** source (any Mac on the
network) or a **Syphon** source (same Mac). The livestream lower third stays lyrics-only, because the
notation arrives on ProPresenter's live video layer, which the lower-third screen's Look turns off.

```
ProPresenter ──(HTTP status stream: slide text)──► Notation Companion
     ▲                                                  │ match slide text → verse + lines
     │                                                  │ Verovio (MEI → SVG) → WebKit → PNG with alpha
     └────────────── NDI "Notation" / Syphon ◄──────────┘ compose 1920×1080 frame
```

## Running it

```sh
./scripts/bundle.sh            # builds dist/NotationCompanion.app (bundles libndi and, if built, Syphon)
open dist/NotationCompanion.app
```

### Releases (for the ProPresenter Mac)

Push a `v*` tag (e.g. `git tag v0.2.0 && git push origin v0.2.0`), or run the **Release** workflow by hand. GitHub
Actions builds a universal app, signs it with GSBC's Developer ID, notarizes it and attaches
`NotationCompanion-<version>.zip` to the release. Unzip it on the ProPresenter Mac and move it to Applications.

The workflow needs these repository secrets:
- `MAC_DEVID_CERT_P12` / `MAC_DEVID_CERT_PASSWORD`: the Developer ID certificate, set by
  `scripts/signing/create-developer-id.sh`.
- `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`: an App Store Connect API key, used for notarization.

`scripts/release.sh` does the same on a Mac that has the certificate in its keychain.

During development, `swift run NotationCompanion`; set `NOTATION_DEBUG=1` to log ProPresenter updates
and matches.

### ProPresenter setup (once)

1. **Settings › Network:** enable the network API. Put its port into the companion's settings (default 55980).
2. **Settings › Inputs:** add the NDI source **"<this Mac> (Notation)"**. Leave **Premultiplied** off: the
   companion sends straight alpha.
3. **Looks:** in the front-screen Look, keep **Video Input** on. In the livestream lower-third screen's Look,
   turn it **off**.
4. Put the video input on the **live video layer** (Media Bin › Video Inputs), not inside a slide. A
   video-input element inside a slide follows the *slide* layer, so it would appear on the lower third too.

### How following works

- **Song:** the active presentation's name is matched to a song title or its aliases. Arrangement suffixes
  like "– [ Default ]" are fine.
- **Lines:** the current slide's text is matched word by word against each verse's lyric lines. Hyphens,
  punctuation and small wording differences (Saviour/Savior, heav'nly/heavenly) are tolerated. When the
  same line repeats (a refrain), the match continuing on from the last position wins.
- **Speed:** the live slide is polled every 30 ms, because ProPresenter's update stream reports changes
  200–350 ms late. The next slide's lines are drawn in advance, so a change reaches the output in ~50 ms.
- **No match:** the output goes blank, for title slides and announcements (configurable).
- **Manual control:** when following is off, ⌘← / ⌘→ step through the song, clicking a lyric line jumps
  there, and ⌘B blanks.

## Song library

Each song is a folder in `~/Library/Application Support/GSBC.NotationCompanion/Library/` (changeable in
Settings):

```
silent-night-holy-night/
  song.json     title, aliases, transpose, hymnal ref, approval
  score.mei     the notation (MEI: Verovio's native format; MuseScore 4 opens and saves it)
  history/      every previous score.mei, time-stamped (imports and on-the-day edits)
```

- **Display lines** are the score's systems (its `<sb/>` breaks), so engrave or OMR one display line per
  system.
- **Import:** use ⌘I in the app or `notation-tool import`. MusicXML is converted to MEI once, on import.
- **Approval:** songs are marked unapproved until someone signs them off in the inspector. Any edit clears
  the approval.

## On-the-day edits

**Edit…** opens the full score. Click a note or a syllable, then:

| Key | Edit |
|---|---|
| ↑ / ↓ | move one line/space (⇧ = octave) |
| `#` `-` `=` / `0` | sharp, flat, natural / remove accidental |
| `3`–`7` | sixteenth, eighth, quarter, half, whole (MuseScore numbering) |
| `.` | toggle dot |
| ⌫ | note → rest (or drop it from a chord) |
| syllable | retype it in the field below the score |

- **Applying:** ⌘Z undoes. **Save & Send** writes the score (the previous version goes to `history/`) and
  updates the output.
- **Bigger changes** (bars, voices, beams): open `score.mei` in MuseScore.

## notation-tool

```sh
swift run notation-tool import file.musicxml --id silent-night --title "Silent Night Holy Night"
swift run notation-tool lyrics silent-night          # every verse/line as the matcher sees it
swift run notation-tool proof silent-night --out /tmp/proof [--style hymnal]
swift run notation-tool frame silent-night --verse 2 --line 1 --out frame.png
swift run notation-tool bench silent-night               # time rendering every line
swift run notation-tool ndi-sources                  # what's on the network
swift run notation-tool ndi-grab Notation --out f.png  # grab one frame, as ProPresenter would receive it
```

## Dependencies

- **Verovio 6.4.1** (LGPL): a SwiftPM dependency pinned by commit.
- **NDI runtime:** loaded at runtime. `bundle.sh` copies `libndi.dylib` into the app, from the NDI SDK for
  Apple, `$LIBNDI`, or the YoloPTZ project. NDI® is a registered trademark of Vizrt NDI AB; see
  https://ndi.video.
- **Syphon:** `scripts/build-syphon.sh` builds it into `vendor/`. That needs Xcode's Metal toolchain:
  `xcodebuild -downloadComponent MetalToolchain`. Without it, everything else still works.

## Source material

`source/` (git-ignored, because the content is licensed) holds the carol slide images extracted from the
DigitalSongsAndHymns `.ppt` files: one PNG per verse-line, plus verse-1 pages for OMR. The `tools/` scripts
recreate them.
