# 甜蜜三连 0.9.7(40)广告年龄分流 QA 说明

## 基线与包
- 基线:0.9.6(39)。本版只改两处:
  1. 年龄题加中性「暂不回答」(红米 39 反馈:只有四个年龄段、点遮罩无效、返回键退出游戏、重开后主页再次拦截)。
  2. 数字统一用游戏字体:阿拉伯/泰/印地/韩/日语里金币、体力、计数、倒计时等纯数字之前用各自语言的字体,泰/印地/阿拉伯语还会被缩小、偏低;现在 17 种语言数字的字体、字号、位置与中文一致(自动检查覆盖主页、地图、商店、糖果屋、关卡和签到/奖励/胜利/体力弹窗)。
- 其余与 39 相同。每日任务不在本版。
- 正式未签 AAB:`C:\work\sweet-play-candidate-097\out\candy-house-v0.9.7-play-candidate-unsigned.aab`,包名 com.candyhouse.game,versionCode 40,正式 AdMob ID。
- QA APK:`C:\work\sweet-play-qa-097\out\candy-house-v0.9.7-qa.apk`,包名 com.candyhouse.game.qa,"Candy House QA",可调试,Godot 调试密钥,Google 示例应用 ID + 测试激励单元,与 Play 原包可并存。
- SDK 未换:GMA Next-Gen ads-mobile-sdk 1.4.0、UMP 4.0.0(本轮不迁移 SDK)。

## 规则
1. 广告开始前先问中性年龄:标题"选择年龄段",说明"为了给你合适的游戏体验,请选择你的年龄段。只保存在本机,不会上传。";五个同样式按钮:12 岁及以下 / 13–15 岁 / 16–17 岁 / 18 岁及以上 / 暂不回答(最后一个)。没有默认项、没有关闭钮、不提广告或奖励。安卓返回键 = 暂不回答(不再退出游戏)。
2. 只在存档里存年龄段(`age_band`:under_13 / 13_15 / 16_17 / 18_plus / unknown(暂不回答)),不存生日、不上传、不进统计。
3. 选 18 岁及以上:立即走原有流程(UMP update → 需要时弹表单 → 原生 canRequestAds → 初始化广告 SDK → 加载激励广告)。
4. 选其他三项、暂不回答,或还没回答:不创建广告后端,不发 UMP 请求,不调用 MobileAds.initialize,不加载、不展示任何广告;所有"看广告"入口不显示或不可点,游戏照常免费玩。已买"去广告"的玩家照旧免费直接领奖。选了未满 18 或暂不回答都不会再问(重启、回主页都不拦截;清数据重装才会)。
5. 什么时候问:新装首进仍直达第 1 关教学(条款之后),**第 1 关胜利弹窗点"下一关"时**才问,答完进第 2 关开局;老档(含 38 用户升级)下次进主页时问。"预览付费商品"期间不问。只在能跑真实广告的安卓包里问(电脑试玩版不问)。

## 原生启动入口核对(本版清单)
- 清单里广告相关只有 `com.google.android.libraries.ads.mobile.sdk.common.AdActivity`(不导出)和 APPLICATION_ID meta-data;**没有** MobileAdsInitProvider 一类的自动初始化 provider。
- `androidx.startup.InitializationProvider` 只挂了 WorkManagerInitializer 和 ProfileInstallerInitializer(通用库,不调用广告/UMP)。
- 广告插件(Poing,10 个 GodotPlugin)反编译核对:`onMainCreate` 只建一个空 FrameLayout;GMA 的 `MobileAds.initialize` 只在脚本调用 `initialize()` 时执行,UMP 只在脚本调用 update / 读状态时执行。这些调用全部在 `admob_backend.gd`,而它只在答 18 岁及以上后才创建。
- 需留意:WorkManager 在启动时初始化。若这台设备以前装过 38 及更早版本并跑过广告 SDK,SDK 当时排下的后台任务可能被 WorkManager 继续执行;新装、或从没跑过广告 SDK 的设备没有这类任务。

## 切换与日志
- 让本机重新回答年龄(QA 包可调试,用 run-as 写配置,下次冷启动生效、只生效一次):
```
adb shell am force-stop com.candyhouse.game.qa
'{"age_reset":true}' | adb shell "run-as com.candyhouse.game.qa sh -c 'cat > files/qa_ump.json'"
```
  可与原有字段同写,例如 `{"age_reset":true,"geography":"eea","simulate":"none","reset":true}`(同时清 UMP 同意)。
- 日志:`adb logcat -s godot:I`
  - `AGE start wait_age ads_backend=none`:启动时没有 18+ 答案,广告后端未创建。
  - `AGE start start ads_backend=created`:已答 18+,启动即走 UMP。
  - `AGE answered 18_plus ads_backend=created`:刚选 18+,此刻才开始 UMP。
  - `AGE answered unknown ads_backend=none`:选了暂不回答(或按了返回键);`AGE answered 13_15 ads_backend=none` 等同理。
  - `AGE reset`:QA 清除了年龄答案。
  - `UMP ...` 各行同 0.9.0(refresh / form / status / sdk_init / rewarded_load...)。**未答或未成年时不应出现任何 `UMP ` 行。**
- 原生侧佐证(未答或未成年时应为空):`adb logcat | grep -iE "UserMessagingPlatform|MobileAds|ads.mobile.sdk|gma_"`

## 建议用例与预期
| 用例 | 预期 |
|---|---|
| 新装首启、联网 | 条款 → 第 1 关教学,无年龄题;日志 `AGE start wait_age`,无 `UMP` 行 |
| 第 1 关胜利 → 下一关 | 先出年龄题,答后出第 2 关开局 |
| 选 13–15 / 16–17 / 12 及以下 | 无 `UMP` 行、无广告 SDK 原生日志;胜利翻倍、复活、体力、道具、每日免费金币等"看广告"入口不显示或不可点;可继续正常玩 |
| 暂不回答(新装:第 1 关胜利 → 下一关) | 日志 `AGE answered unknown ads_backend=none`;直接出第 2 关开局;无 `UMP` 行、无广告 SDK 原生日志;看广告入口不显示或不可点 |
| 年龄题上按安卓返回键 | 同暂不回答,不退出游戏;之后在主页按返回键照旧退出 |
| 暂不回答后冷启动 / 回主页 | `AGE start wait_age ads_backend=none`,不再出年龄题,正常续玩 |
| 老档(39 已拦截未答)升级到 40 | 进主页出年龄题(此时有暂不回答);选后不再出 |
| 选 18+ | `AGE answered 18_plus` → `UMP refresh ...` → 与 0.9.0 相同的同意与广告流程 |
| 选 18+ 后冷启动 | `AGE start start` → UMP 流程,不再问年龄 |
| 未答就杀进程 | 下次 `AGE start wait_age`,进主页再问 |
| 老档(38 升级到 40) | 进主页先问年龄;答前无 `UMP` 行 |
| 未成年 + 已买去广告 / 永久权益 | 所有奖励入口照旧免费直接领;恢复购买正常 |
| 断网 | 年龄题照常;选 18+ 后同 0.9.0 断网逻辑(refresh_failed → 读原生 canRequestAds) |
| 隐私选项 | 只有 18+ 且 UMP 要求时设置里才出现 |
| 审核"预览付费商品" | 预览期间不弹年龄题;退出预览后按上面规则 |
