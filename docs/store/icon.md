# App icon (from 1.2.1)

1.2.1: the dessert-tile tower seen from straight above (a rainbow lollipop tile on top, layers of the game's own desserts around), no text; approved by the producer on 2026-12-02. Android set from the art session (/tmp/candy-icon-final_20261202_190438): app_icon_1024 = the approved picture (SHA-256 8dfc1a56...), adaptive foreground = the centre tower inside the 61% safe circle, background = the tile face colour, monochrome = the lollipop and bow silhouette; play_icon_512 for the store. app_icon.ico rebuilt from it (16-256 px).

## Earlier icon (1.1.7 - 1.1.9)

Picture: the whole candy house behind, and in front one row of three equal game tiles (pink macaron, strawberry cupcake, chocolate sprinkle donut) standing up with a warm golden glow, on the soft pink candy shop backdrop of the feature graphic. Chosen by the producer on 2026-11-30 (round 4, option 1), after rounds with staggered or lying tiles were rejected.

| File in the repo | Source (C:\work\candy-house-store\icon) | Use |
|---|---|---|
| assets/brand/app_icon.png | app_icon_1024.png | launcher_icons/main_192x192 |
| assets/brand/app_icon_fg.png | adaptive_fg_1024.png | adaptive foreground (subject inside the centre 61% circle) |
| assets/brand/app_icon_bg.png | adaptive_bg_1024.png | adaptive background (same backdrop, house and tiles removed) |
| assets/brand/app_icon_mono.png | adaptive_monochrome_1024.png | Android 13+ themed icon: solid silhouette |

Play store icon (512) and iOS 1024 live in C:\work\candy-house-store\icon; the producer's assistant uploads the store icon.
Prompts: art/prompts/icon_r4_pink (master), icon_r4p_fg, icon_r4p_bg, icon_r4_mono; style anchor art/style/anchor.png; drawn with tools/art_gen.ps1 (game-studio-pipeline 03).
Checks: circle / squircle / rounded masks keep the house and all three tiles; readable at 48 px on white and black.
