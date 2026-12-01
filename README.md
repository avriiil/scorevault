# ScoreVault

A centralized SwiftUI app to listen and tag to your DJ Library on iPhone and Mac. It plays your own music files and lets you tap buttons to set the **Genre** and add predefined tags to the **Comments** field. Changes are written into the audio file itself (ID3 for MP3/AIFF/WAV, MP4 tags for M4A), so Rekordbox and Traktor see them.

<img width="1440" height="900" alt="image" src="https://github.com/user-attachments/assets/07f7a9cc-60e0-40d8-9429-3632882957cd" />

This README has been auto-generated and may contain mistakes.

## What it does

- Pick a folder (for example in iCloud Drive). All MP3, AIFF, WAV and M4A files in it, including subfolders, are listed. The same folder on iPhone and Mac keeps both in sync through iCloud Drive.
- Tap a track to play it. The **waveform** of the whole track is shown in the style of Rekordbox: red = bass, green = mids, blue = highs (each slice is coloured by whichever frequencies dominate), with the played part dimmed. Click or drag on it to jump to any point. Previous/next and play/pause are below it. A finished track moves on to the next one in the list you're viewing.
- **Sidebar like Apple Music:** **Songs** (everything in the folder) and your **Playlists**. Use **New Playlist** at the bottom of the sidebar. Add songs with right-click (press and hold on iPhone) > Add to Playlist, or drag a song onto a playlist on the Mac. Inside a playlist you can drag to reorder, and Remove from Playlist (or swipe on iPhone) takes a song out of the playlist only. It never deletes the file.
- Your genre list, tag list and separators are saved in "DJTagger Settings.json" in your music folder and sync between devices through iCloud Drive. A device that still has the default lists never creates this file, so it can't overwrite lists you customised elsewhere. Open the app on the device with your customised lists first.
- Playlists are saved in one file in your music folder ("DJTagger Playlists.json"), so iCloud Drive keeps them in sync between iPhone and Mac. They store paths relative to the folder, so renaming or moving files outside the app breaks those entries.
- **BPM box** at the right of the player controls: shows the BPM stored in the file and lets you type a new one, with up to 2 decimals (e.g. 127.98). It is only written to the file when you change it. Clearing the box removes the BPM tag. **Detect** analyses the audio, fills in the BPM and saves it; **÷2** and **×2** fix a half or double tempo. Detection works best on music with a steady beat.
- **Genre buttons:** tap one or several. Selected genres are joined into one string in your genre order, e.g. `House, Disco`, and written to the file's Genre field. Tap a selected genre again to remove it. Genres already in the file that aren't one of your buttons are kept and shown as selected chips.
- **Comment tag buttons:** tap several. They are joined into one string in your tag order, e.g. `Warm-up, Vocal`, and written to the Comments field.
- Existing comment text that isn't one of your tags is kept (shown as "Includes existing text...", with a Remove button).
- Changes are saved about 0.7 seconds after the last tap, and when you switch tracks or leave the app.
- "Only tracks without a genre" filter in the ... menu, to work through untagged tracks.
- Edit your genre list, tag list and the two separators (one for genres, one for comment tags) in Settings. Each separator has a symbol plus switches for a space before and after it. 

## Set up in Xcode (needs Xcode 26 or later)

This repo is a ready-to-open Xcode project (`ScoreVault.xcodeproj`), with the SFBAudioEngine package dependency, sandbox entitlements and signing already configured.

1. Open `ScoreVault.xcodeproj`. The SFBAudioEngine package resolves itself on first open; this can take a while.
2. Target > Signing & Capabilities: choose your Apple ID as the team (signing is set to Automatic).
3. Run on My Mac, then on your iPhone (turn on Developer Mode in iPhone Settings > Privacy & Security). With a free Apple ID the iPhone build expires after 7 days and has to be reinstalled.
4. In the app, tap the folder button and choose your music folder.

## Before you trust it with your library

1. Copy 5 tracks to a test folder, or back up the library.
2. Tag them in the app, then open them in Mp3tag or Kid3 and check that Genre and Comments are in the files.
3. Import them into Rekordbox and Traktor. For tracks already in those programs, use Reload Tag first.
4. Check each format you use (MP3, AIFF, WAV, M4A). WAV tags are the least consistently read between programs, so test those especially.

## Import playlists into Rekordbox

ScoreVault writes a file called `ScoreVault Rekordbox.xml` into your music folder. It is rewritten a few seconds after you change a playlist or a tag.

1. In Rekordbox, open Preferences > Advanced > Database. Under **rekordbox xml** > **Imported Library**, click Browse and choose `ScoreVault Rekordbox.xml` in your music folder.
2. If you don't see **rekordbox xml** in the Rekordbox sidebar, turn it on in Preferences > View > Layout.
3. In the sidebar, open **rekordbox xml** > Playlists. You'll see your ScoreVault playlists there.
4. Right-click a playlist and choose **Import Playlist**. This copies it into your own Rekordbox collection, and Rekordbox analyses any tracks it doesn't know yet (this can take a while).
5. If tracks are missing after re-importing a playlist you imported before, right-click it and use **Import To Collection** instead.

> [!CAUTION]
> **Rekordbox does not update your playlists automatically.** Pointing Rekordbox at the XML file only makes the playlists *visible* under **rekordbox xml**. They are not part of your Rekordbox collection until you import each one **manually** (step 4). After that, playlists you create or edit in ScoreVault are **not** updated in Rekordbox. To bring changes over, import the playlist again from **rekordbox xml** each time.

## Known limits

- Tags are only written into the file. Nothing is stored in a database, so Music, Rekordbox and Traktor won't know about changes until they re-read the file.
- If a file is only in iCloud and not on the device, it is downloaded when you select it (this can take a while; cloud-only files show a cloud icon).
- If iCloud Drive syncs a file while the app is writing to it, one of the two edits could win. Wait for "Saved to file" before closing the app.
- Genre and tag names can't contain their separator. Some DJ software treats the Genre field as a single value, so a combined genre like `House, Disco` may show as one entry. Check how Rekordbox and Traktor display it.
- Artist, title and other fields are shown but not editable.
- Decimal BPM is written as text into the ID3 tag (MP3, AIFF, WAV). M4A files store BPM as a whole number, so decimals are rounded there. Check in Mp3tag that a decimal BPM really reaches your files before relying on it.
