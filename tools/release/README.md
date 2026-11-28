# Release build scripts

Scripts that produced each Play candidate, kept as a record. `1.0.1/` built 1.0.1 (44):

- `cand101b.ps1` / `cand101v.ps1`: Play candidate AAB, build and verify (bundletool manifest, dex markers, bundle tests).
- `qa101b.ps1` / `qa101v.ps1`: QA APK, build and verify.
- `build101.ps1`: desktop build; `deps101.ps1`: dependency comparison; `chain101b.sh`: the full chain.

They were run on the Windows build PC and still name the old locations: the repo at C:\work\sweet-triple, the Godot engine under C:\work\sweet-triple-launch\engine, the Android template and bundletool from C:\work\sweet-play-internal-052, the JDK under C:\work\android. Since the 2026-11-28 move, the projects live under E:\Projects and the toolchain belongs in E:\Toolchain; adjust those paths before reuse.

Keys are never in these scripts: the GameAnalytics keys are read from C:\work\secrets (now E:\Vault\work-secrets) into the build copy only, and only their lengths are printed.
