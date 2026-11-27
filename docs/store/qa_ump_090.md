# 甜蜜三连 0.9.0 QA APK 真机测试说明(UMP / 广告门控)

## 包
- 文件:`C:\work\sweet-play-qa-090\out\candy-house-v0.9.0-qa.apk`
- 包名 `com.candyhouse.game.qa`,应用名 “Candy House QA”,versionName 0.9.0-qa,versionCode 38
- 可调试(debuggable),只为能用 `adb shell run-as` 写入 QA 设置;正式候选不可调试
- 可与 Play 原包 `com.candyhouse.game` 并存;存档、同意状态各自独立
- 签名:本机 Godot 调试密钥(仅供侧载 QA),不是上架密钥
- AdMob 应用 ID 用 Google 官方示例 `ca-app-pub-3940256099942544~3347511713`;激励广告用 Google 测试单元,不产生真实广告
- 未带 GameAnalytics(本机网络屏蔽其仓库,与候选一致)
- 小米机型 `adb install` 需要在手机上点“继续安装”(USB 安装确认)

## 门控逻辑(候选与 QA 相同)
1. 每次冷启动先发出 UMP `requestConsentInfoUpdate`。
2. 等这一轮回调(成功或失败)返回后,才读取 Android UMP SDK 自身的 `canRequestAds()`(原生,经 JavaClassWrapper 调用,不是从 consentStatus 推算)。按 Godot 4.7.2 源码,Java 的 boolean 经 JavaClassWrapper 返回时是整数 1/0;37 拿它和 true 比较,Godot 4 对此报运行时错误,函数返回 null(红米日志里的 `canRequestAds=<null>`)。这一点是从源码推断的,真机上看 QA 日志里 `UMP native canRequestAds returns …` 那一行即可确认。0.8.9 起整数和布尔两种都能正确读取。
3. 需要表单时(EEA / 美国受管州),先弹表单,关闭后再读一次。
4. `canRequestAds()` 为真才初始化广告 SDK、加载激励广告;为假时广告保持关闭。
5. 在拿不到原生 SDK 的环境里一律按 false 处理(宁可不出广告)。
6. UMP 请求在应用启动时就发出,与游戏自己的条款弹窗并行(0.8.6 起如此,本版未改);EEA 新装时同意表单可能先于条款出现。

## 切换方式
- 游戏内:设置 → “UMP 调试(QA)”:地区(真实网络 / EEA / 其他地区 / 美国受管州)、模拟(正常 / 请求失败 / 离线)、“下次启动清除同意”。重启后生效。
- 脚本切换(QA 包可调试):先停掉应用,把设置文件写进应用目录 `files/qa_ump.json`,再冷启动。键:`geography` = real / eea / us_state / other;`simulate` = none / failure / offline;`reset` = true(本次启动先清除已存的同意,用后自动从文件里去掉)。
  - PowerShell:
```
adb shell am force-stop com.candyhouse.game.qa
'{"geography":"eea","simulate":"none","reset":true}' | adb shell "run-as com.candyhouse.game.qa sh -c 'cat > files/qa_ump.json'"
adb shell run-as com.candyhouse.game.qa cat files/qa_ump.json
adb shell monkey -p com.candyhouse.game.qa -c android.intent.category.LAUNCHER 1
```
  - 也可以 `adb push qa_ump.json /data/local/tmp/`,再 `adb shell run-as com.candyhouse.game.qa cp /data/local/tmp/qa_ump.json files/qa_ump.json`(个别机型的 SELinux 不允许这条)。
  - 恢复默认:`adb shell run-as com.candyhouse.game.qa rm files/qa_ump.json`
  - `simulate=failure`:当轮真实 update 仍然跑完,回调回来后再按失败处理;`simulate=offline`:另外让广告加载按离线失败处理
  - 设备会以 ANDROID_ID 的 MD5 自动登记为 UMP 测试设备,ID 不写进任何日志
  - 0.8.8 README 写的 `am start --esa command_line_params` 无效:Godot 4.7.2 只对未导出的 Activity 读取这个参数,0.9.0 已删去

## 日志
`adb logcat -s godot:I`,看以 `UMP ` 开头的行,每行带当时的 `consentStatus`、`privacyOptions` 和原生 `canRequestAds`,不含任何广告、应用或设备 ID。游戏内 QA 面板也显示最近 16 行。

| 步骤 | 含义 |
|---|---|
| `consent_reset` | 已清除同意 |
| `refresh region=…` | 已发出当轮 update |
| `refresh_ok` / `refresh_failed` | 当轮 update 的真实回调 |
| `refresh_simulated failure real=ok/failed` | 模拟失败,括号里是真实回调结果 |
| `form_shown` / `form_dismissed` | 同意表单 |
| `native canRequestAds returns int` | 首次读取原生值时记一次返回类型(只为排查) |
| `status` | 此刻读取原生 canRequestAds 做门控 |
| `ads_paused` | 门控为假,广告关闭 |
| `sdk_init` / `sdk_ready` | 广告 SDK 初始化 |
| `rewarded_load` / `rewarded_loaded` / `rewarded_load_failed` | 激励广告加载(失败 30 秒后重试) |

## 建议用例与预期
| 用例 | 预期日志 |
|---|---|
| 新装首启、联网 | 游戏条款 → 直接进第 1 关教学;`refresh_ok … status … canRequestAds=true … sdk_init`(真实地区通常 NOT_REQUIRED) |
| EEA + reset、联网 | `refresh_ok` → `form_shown`;同意后 `form_dismissed` → `status canRequestAds=true` → `sdk_init` → `rewarded_loaded`;随后游戏弹一次“隐私选项”提示 |
| 美国受管州 + reset、联网 | 同上(是否弹表单取决于 AdMob 对该应用 ID 的消息配置) |
| 其他地区 + reset、联网 | `refresh_ok`,无表单,`canRequestAds=true` |
| 有历史同意、真实断网冷启动 | `refresh_failed` → `status canRequestAds=true` → `sdk_init` → `rewarded_load_failed`,联网后重试成功 |
| 无历史同意(先 reset)、真实断网冷启动 | `consent_reset` → `refresh_failed` → `status canRequestAds=false` → `ads_paused`,不初始化广告 SDK |
| 断网首启教学 | 条款 → 第 1 关教学正常可玩,广告关闭不影响 |
| 模拟失败(有历史 / 无历史) | `refresh_simulated failure real=ok` 之后分别为 `canRequestAds=true` / `false` |
