# 甜蜜三连 1.0.1(44)同源交付与验收核对

> 编写:2026-11-28。✅ = 我已在包或代码里核实;📱 = 需要在红米上验(统筹执行)。

## 1. 同源
- 源码:提交 `6d9a01a`,分支 release/1.0.1-44,已推到 github.com/gaohaijuan/sweet-triple ✅
- 两个包的构建副本逐文件对比过 scripts、data、tests、android_bridge、scenes、i18n(QA 包还对比了 addons)。和这个提交相比只差两处,都是构建时写进副本的 ✅:
  - data/analytics.json:统计密钥,只写进构建副本;
  - data/build.json:构建开关。
- 上架候选(未签名):`C:\work\sweet-play-candidate-101\out\candy-house-v1.0.1-play-candidate-unsigned.aab`,139787402 字节,SHA256 `58D38DBE284564CF3BDD9209DBF3CE912FEB6EC69ACE3077CDB0E86813334000`
- QA 包:`C:\work\sweet-play-qa-101\out\candy-house-v1.0.1-qa.apk`,240334122 字节,SHA256 `B7EA526A5FA47072F20D3747C2AEEF37AB1A99FA0E36C022B24DEA2F7F5933FA`

## 2. 两包最终合并清单 ✅
- 依据:
  - AAB 用 `bundletool dump manifest`;
  - QA 包用 aapt2 8.6.1 的 `dump xmltree`(读的是 APK 里的二进制清单),再和 Gradle 打包用的 packaged_manifests 对照,结果一致。
- 两包组件和权限逐项相同,只有下面几处不同:
  | 项目 | 上架包 | QA 包 |
  |---|---|---|
  | 包名 | com.candyhouse.game | com.candyhouse.game.qa |
  | versionName | 1.0.1 | 1.0.1-qa |
  | debuggable | 无 | true |
  | APPLICATION_ID | 正式 ID(ca-app-pub-9619…) | Google 示例 ID(ca-app-pub-3940…) |
  | versionCode | 44 | 44 |
- 两包都有的 8 个权限:
  - INTERNET、ACCESS_NETWORK_STATE、VIBRATE、WAKE_LOCK、FOREGROUND_SERVICE(WorkManager 带的);
  - com.android.vending.BILLING、com.google.android.gms.permission.AD_ID;
  - 自己包名下的 DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION。
- 两包都**没有**:
  - `MobileAdsInitProvider`;
  - `ACCESS_ADSERVICES_AD_ID`、`ACCESS_ADSERVICES_ATTRIBUTION`、`ACCESS_ADSERVICES_TOPICS`。
- 启动时会运行的 provider 只有两个:`androidx.core.content.FileProvider`;`androidx.startup.InitializationProvider`,里面只有 WorkManagerInitializer 和 ProfileInstallerInitializer。
- 上架包与 43 相比:只少了上面这 1 个 provider 和 3 个权限,没有新增 ✅。
- 两包 minSdk 24、targetSdk 36;allowBackup=false。

## 3. 拒绝分支不发广告请求:不只靠 logcat
### 3.1 代码 ✅
- 包里只有 `CandyAds.java` 这一处调用广告 SDK(`MobileAds` / `RewardedAd`)。调用点:adsInitialize、adsConfiguration、rewardedLoad、rewardedShow,以及 QA 专用的 openAdInspector。
- 游戏层的调用条件:
  - `adsInitialize` 只在 `_start_ads()` 里调;
  - `rewardedLoad` 只在 `_load_rewarded()` 里调;
  - 两处都要求 `_rewarded_only_can_request()` 为真:UMP 已刷新、`canRequestAds`、GDPR 适用时 TCF 第 1 项已同意,并且年龄和地区仍合格;
  - `adsConfiguration` 只在 SDK 启动之后、加载之前读回时调用。
- 拒绝时游戏走的是 `ads_paused`,把已缓存的广告丢掉,不会调用 SDK。
- 12 岁及以下、暂不回答、未答、地区未知:根本不创建广告后台,UMP 也不调用。
- 单元测试 `gma_backend_tests` 用假桥记录每一次调用,并断言:
  - 青少年未同意第 1 项用途、或 consent 不允许时,`adsInitialize` 和 `rewardedLoad` 调用次数都是 0;
  - 读回的配置不是 CHILD/G 时不加载;
  - 回前台失去资格时丢弃缓存的广告,不展示、也不再加载。
- **注意**:QA 面板里的「Ad Inspector」按钮会直接调用 `MobileAds.openAdInspector`,这会启动 SDK。测拒绝分支时**不要点它**。正式包里没有这个入口(`qa` 为假时不执行)。

### 3.2 设备上的旁证 📱(不改手机网络)
游戏自己不联网,只有两个例外:
- 统计:只对 18 岁以上并且勾选同意的玩家开启;
- UMP。

结算走 Play 商店进程,不算在本应用的 uid 上。所以可以按应用 uid 看流量:
```
$uid = ((adb shell dumpsys package com.candyhouse.game.qa) | Select-String 'userId=(\d+)').Matches[0].Groups[1].Value
(adb shell dumpsys netstats detail) | Select-String "uid=$uid " -Context 0,4
```
- 12 岁及以下 / 暂不回答:从冷启动到在主页、关卡里玩一会儿,本应用 uid 的 rb/tb 应该**不增加**。这一档连 UMP 都不调用,所以这是网络层面的直接证据。
- 青少年(英国模拟)在 UMP 里拒绝:只会多出 UMP 的同意信息和表单流量(几十 KB 量级)。拿同一流程里点同意、加载并看完一条测试广告的流量做对照,两者差距应当明显。
- 应用私有文件对照(QA 包可调试,可以 run-as):
  1. 每轮开始前 `adb shell pm clear com.candyhouse.game.qa`。这只清 QA 包自己的测试数据,包括 UMP 同意。
  2. 一轮结束后运行:
     ```
     adb shell run-as com.candyhouse.game.qa sh -c 'ls -la shared_prefs databases no_backup app_webview 2>&1'
     ```
  3. 先跑同意分支,记下 SDK 启动后才出现的文件;拒绝分支里这些文件都不应出现。UMP 表单本身也会建 WebView 目录,所以以两轮对比后多出来的文件为准。

## 4. 冷启动和切后台返回 📱
- 冷启动:
  ```
  adb shell am force-stop com.candyhouse.game.qa
  adb shell monkey -p com.candyhouse.game.qa -c android.intent.category.LAUNCHER 1
  adb logcat -s godot:I
  ```
  每次冷启动都应出现 `ADS launch init_provider_present=false`。
  - 已同意的成人或合格青少年,依次出现:
    - `AGE eligibility … mode=adult|teen`
    - `UMP refresh …` → `UMP status …` → `UMP sdk_init`
    - `ADS config_set …` → `ADS sdk_ready readback …`
    - `UMP rewarded_load` → `ADS readback before_load …` → `UMP rewarded_loaded` / `ADS request_config_at_load …`
  - 未答、拒绝、受限的情况:不出现 `ADS config_set` 及之后的行。
- 切后台返回(青少年):
  1. 广告已加载(看到 `UMP rewarded_loaded`)后按 Home。
  2. 在后台写入受限地区。不要带 prep、reset、age_reset:
     ```
     '{"region":"conflict","geography":"eea"}' | adb shell "run-as com.candyhouse.game.qa sh -c 'cat > files/qa_ump.json'"
     ```
  3. 回到游戏。应出现 `ADS loaded_ad_dropped resume`,看广告入口变为不可用,不展示、也不再加载。
  4. 把地区写回 gb 后冷启动,重新判定并加载。
- 成人切后台返回:不重新判定年龄和地区,已加载的广告保留。

## 5. 成人和两档青少年:初始化并完成测试激励 📱
- 按 qa_101.md 的首个端到端用例,加上 reward_entries_101.md 的 12 个入口。每档都测「看完后关闭」和「中途关闭」,并记下关闭按钮出现的秒数。
  | 档 | 写入 qa_ump.json | 年龄题 | 期望 |
  |---|---|---|---|
  | 成人 | `{"age_reset":true,"reset":true,"geography":"eea","prep":{"lives":0,"ads_reset":true,"tutorial_done":true,"unlocked":5}}` | 18+ | `ADS config_set set treatment=UNSPECIFIED rating=unset`;看完 `ADS reward_earned` → `ADS closed result=earned`,体力 +1 |
  | 13–15 | 同上,另加 `"region":"gb"` | 13–15 | `UMP refresh … under_age=false`;`config_set`、`sdk_ready`、`before_load`、`request_config_at_load` 四处都是 `treatment=CHILD rating=G`;看完发奖 |
  | 16–17 | 同上,另加 `"region":"gb"` | 16–17 | 同 13–15 |
  | 拒绝 | 同 13–15,在 UMP 表单里拒绝 | 13–15 | `purpose1=0` → `UMP ads_paused`;没有 `ADS config_set`;入口不可用;按第 3.2 节取旁证 |
- 每次发奖都会有 `AGE reward placement=<入口> mode=<adult|teen> earned=true`。

## 6. 本版已知限制
- 地区是 QA 模拟,不是英国当地实测。正式包读真实的 SIM 和网络国家,没有模拟入口。
- QA 的 Ad Inspector 按钮会启动 SDK,见第 3.1 节。只影响 QA 包;下个版本改为 SDK 已启动时才可用。
