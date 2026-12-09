# MijWiz · مِجوِز

A personal, Arabic-first music player for Android, built with Flutter.

## Get the app on your phone

1. On GitHub, open the **Releases** section of this repository (or **Actions** → the latest green run).
2. On your phone, open the newest **MijWiz build** and tap the `.apk` file.
3. If Android asks, allow your browser to **install unknown apps**, then tap **Install**.
4. To update later, install the newer APK over the old one. Your playlists and liked songs are kept.

Every push to `main` builds a new APK automatically. You can also start a build by hand: **Actions → Build MijWiz APK → Run workflow**.

## First launch

MijWiz asks for two things so music keeps playing with the screen locked:

- **Notifications**: the playback controls on the lock screen and in the notification shade.
- **No battery restrictions**: important on Samsung phones. For extra safety on Samsung, go to Settings → Battery → Background usage limits → Never sleeping apps → add MijWiz.

## Android Auto (one-time setup)

Android Auto only lists apps installed from the Play Store until you allow other sources:

1. Open Android Auto's settings on the phone (Settings → Apps → Android Auto; on Samsung, "Configure in Android Auto").
2. Tap **Version** about 10 times until developer mode turns on.
3. Open the ⋮ menu → **Developer settings** → turn on **Unknown sources**.
4. Reconnect the phone to the car. MijWiz appears with the other music apps.

## Project layout

| Path | What it does |
|---|---|
| `lib/data/catalog_api.dart` | Reads the music catalogue, caches pages, filters out the source's branding and placeholder pictures |
| `lib/data/arabic_search.dart` | Arabic spelling normalisation and Arabizi search |
| `lib/data/library_store.dart` | Liked songs, playlists, history, play counts |
| `lib/audio/audio_handler.dart` | Background playback, lock screen, Bluetooth, Android Auto |
| `lib/theme/themes.dart` | The five themes (Mahragan is the default) |
| `lib/ui/` | Screens and widgets |
| `android/` | Our Android settings (manifest, icons, Android Auto). The rest is generated during the build. |
| `.github/workflows/build-apk.yml` | Builds the APK on GitHub |
