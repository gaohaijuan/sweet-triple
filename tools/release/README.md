# Release build scripts

Scripts that produced each Play candidate, kept as a record. `1.0.1/` built 1.0.1 (44):

- `cand101b.ps1` / `cand101v.ps1`: Play candidate AAB, build and verify (bundletool manifest, dex markers, bundle tests).
- `qa101b.ps1` / `qa101v.ps1`: QA APK, build and verify.
- `build101.ps1`: desktop build; `deps101.ps1`: dependency comparison; `chain101b.sh`: the full chain.

They were run on the Windows build PC and still name the old locations: the repo at C:\work\sweet-triple, the Godot engine under C:\work\sweet-triple-launch\engine, the Android template and bundletool from C:\work\sweet-play-internal-052, the JDK under C:\work\android. Since 2026-12-01 the E: drive is being emptied: everything still in use stays under C:\work (to become a real folder instead of the E:\work junction), the Android SDK is C:\Android\sdk and the signing keys are in C:\Vault (same layout as the old E:\Vault). Godot's own export reads the SDK from its editor settings (export/android/android_sdk_path, shared by every project on the PC).

Keys are never in these scripts: the GameAnalytics keys are read from C:\work\secrets (a copy in C:\Vault\work-secrets) into the build copy only, and only their lengths are printed.

## One version source (from 1.0.4's scripts on)

The version name is `config/version` in project.godot and the code is `version/code` of the root "Google Play" preset in export_presets.cfg; every root preset that builds com.candyhouse.game carries the same name and code, so a direct export from the editor can never ship an old code. A version bump changes project.godot and those presets together. Build scripts never type a version: they dot-source `version.ps1` (which stops on any mismatch) and, after the export, confirm the bundle's own manifest offline with `Test-BundleVersion`. `tests/release_version_tests.gd` checks the same rules headless.

`1.0.6/` builds 1.0.6 (49): `build106.ps1` desktop preview; `cand106b.ps1`, `qa106b.ps1`, `qa106m.ps1` the Play candidate and QA builds (version from `version.ps1`).
`1.0.7/` builds 1.0.7 (50): same set (`build107.ps1`, `cand107b.ps1`, `qa107b.ps1`, `qa107m.ps1`).
`1.0.8/` builds 1.0.8 (51): same set (`build108.ps1`, `cand108b.ps1`, `qa108b.ps1`, `qa108m.ps1`).
`1.0.9/` builds 1.0.9 (52): same set (`build109.ps1`, `cand109b.ps1`, `qa109b.ps1`, `qa109m.ps1`).
`1.1.0/` builds 1.1.0 (53): same set (`build110.ps1`, `cand110b.ps1`, `qa110b.ps1`, `qa110m.ps1`).
`1.1.1/` builds 1.1.1 (54): same set (`build111.ps1`, `cand111b.ps1`, `qa111b.ps1`, `qa111m.ps1`).
`1.1.2/` builds 1.1.2 (55): same set (`build112.ps1`, `cand112b.ps1`, `qa112b.ps1`, `qa112m.ps1`); the 49.99 and 99.99 coin packs retired from the shop.
`1.1.3/` builds 1.1.3 (56): same set (`build113.ps1`, `cand113b.ps1`, `qa113b.ps1`, `qa113m.ps1`); a checkout ends OK when a resume list delivers its order first, and an old build's order replayed by a purchase update never ends it.
`1.1.4/` builds 1.1.4 (57): same set (`build114.ps1`, `cand114b.ps1`, `qa114b.ps1`, `qa114m.ps1`); the splash health notice (健康游戏忠告) only in the mainland edition, never on Google Play or overseas builds.
`1.1.5/` builds 1.1.5 (58): same set (`build115.ps1`, `cand115b.ps1`, `qa115b.ps1`, `qa115m.ps1`); statistics through Firebase Analytics (CandyAnalytics bridge, google-services.json from `C:\work\secrets\candy-house-google-services.json`, google-services Gradle plugin 4.6.0, Firebase BoM 35.2.0); GameAnalytics removed.
`1.1.6/` builds 1.1.6 (59): same set (`build116.ps1`, `cand116b.ps1`, `qa116b.ps1`, `qa116m.ps1`); no first-launch terms popup (policies in Settings), the age question no longer waits for it, statistics only from the Settings switch.
`1.1.7/` (60), not built on its own and shipped inside 1.1.8: the new app icon (candy house behind a row of three dessert tiles, pink candy-shop backdrop) incl. the Android 13 monochrome layer.
`1.1.8/` builds 1.1.8 (61): same set (`build118.ps1`, `cand118b.ps1`, `qa118b.ps1`, `qa118m.ps1`); policy links on the studio site https://www.tengdagames.com/games/candy-house/ (was tengda-games-studio.pages.dev); first Play update after 1.0.1, carries 1.0.2-1.1.8.
`1.1.9/` builds 1.1.9 (62): same set (`build119.ps1`, `cand119b.ps1`, `qa119b.ps1`, `qa119m.ps1`); fixes from the 1.1.8 Redmi sample: level-start popup closed in a level goes to the map, chest count readable, daily ad "loading" state, longer toast, one size for mechanic introductions, bigger candle counts above covering tiles, full-width Chinese punctuation in the statistics text, rewarded entries hidden when consent rules ads out, QA Ad Inspector only with the SDK running. Rebuilt as 63: toasts on a dark rounded plate. Rebuilt as 64 (63 superseded): no launch image (Android launch screen and window in the loading page's pink #F6AFA5 with a transparent icon, boot splash the same colour), the English logo on the loading page in every language, and a real 0–100% loading figure (data/warm.json, tools/warm_list.gd). Rebuilt as 65 (64 superseded): on the Redmi the Chinese home page froze the bar at 100% for ~0.9 s while its glyphs were rendered; the splash now renders the next page's glyphs (per language, sizes and outlines in data/warm.json) on a worker thread during the bar. QA builds print STARTUP timings to logcat. Rebuilt as 66 (65 superseded): Redmi QA timings showed the first Chinese label entering the tree still cost 0.7 s once (add_child 674-831 ms; the next 0 ms), so the splash now puts the next page's texts in the tree, invisible, two frames after it shows, while the pictures still load; and the Chinese font is cut to the Han characters the game writes (tools/subset_zh_font.py; 14.9 MB to 0.96 MB, the full font kept in tools/fonts_src, ignored by Godot; tests/font_subset_tests.gd checks every text).
- Heavy steps (cand/qa/build scripts, signing) always go through `tools/release/run_heavy.ps1 <script>`: win-orca build queue (C:\work\_tools\buildlock.ps1, one heavy job at a time, released in finally), BelowNormal priority, Gradle without daemon and at most 4 workers. Windows preview exe and desktop shortcut use `assets/brand/app_icon.ico` (pink icon, 16-256 px).
