# 甜蜜三连 Candy House Android:申报依据表 v0.9.7(code 40)

> 用途:给隐私政策、Play「数据安全」「广告 ID」「广告」「内容分级」「目标受众」各项申报提供依据。只写此版本包里**实际启用**的内容。
> 本版只写与 0.8.0(32)的差异;没提到的部分(SDK 清单、权限、购买、邮件、保留与删除、IARC 答题依据、官方依据)与 declaration_basis_0.8.0.md 相同。
> 标记:✅ = 已在包或代码里核实;📄 = 依据 SDK 官方文档;❓ = 待查或待决定。
> 编写:2026-11-27。

## 0. 版本与包体
- 未签名 AAB:`C:\work\sweet-play-candidate-097\out\candy-house-v0.9.7-play-candidate-unsigned.aab`。
  - 144665057 字节,SHA256 7BFC526C826DCADBB84C005402FA57FC5058DA8A6867EB029CBE69C3D1182D38。
  - 包名 com.candyhouse.game,versionCode 40,versionName 0.9.7,正式 AdMob 应用 ID。
- QA APK:`C:\work\sweet-play-qa-097\out\candy-house-v0.9.7-qa.apk`。
  - SHA256 71940B2ED9D6990A66AFE78DFE2CF874A62DAEE5F0A5FDF0F1F063BFCA1BC969。
  - 包名 com.candyhouse.game.qa;Google 示例应用 ID 和测试激励单元;Godot 调试密钥;可调试。
- 清单:与 38(0.9.0)相比只有 versionCode、versionName 两处不同 ✅。
  - 广告相关的启动项只有不导出的 AdActivity 和 APPLICATION_ID;
  - androidx.startup 只挂 WorkManagerInitializer、ProfileInstallerInitializer ✅。
- 四个原生库(arm64-v8a、armeabi-v7a 的 libgodot_android.so、libc++_shared.so)与 0.7.3(27)逐字节相同 ✅,所以 `native-debug-symbols-0.7.3-arm.zip` 照用。
- SDK 未变:GMA Next-Gen ads-mobile-sdk 1.4.0、UMP 4.0.0、Play 结算库 9.1.0;不含 GameAnalytics ✅(dex 标记 0)。

## 1. 与 0.8.0(32)的差异(0.8.1–0.9.7)
| 版本 | 改动 | 对申报的影响 |
|---|---|---|
| 0.8.1 | 统筹修红米冷启动崩溃:广告后端等 MobileAds 初始化完成再加载;只加载激励广告 | 无 |
| 0.8.2–0.8.5 | 「预览付费商品」(审核用):在本机临时存档里试用 9 个商品和 7 个广告奖励,退出即丢弃 | 无;不出设备 |
| 0.8.4 | 糖果屋「收起」家具 | 无 |
| 0.8.6 | 新装直接进第 1 关;只有 UMP 说可以请求广告(canRequestAds)时才请求广告 | 收紧:同意未就绪时不请求广告 |
| 0.8.7 | 对局顶部金币框和关卡名 | 无 |
| 0.8.8–0.9.0 | 从原生 UMP 读 canRequestAds | 无新数据;只读同意状态 |
| 0.9.1–0.9.5 | 糖果屋家具摆放 | 无 |
| 0.9.6 | 13+ 广告年龄分流:中性年龄题,只有选「18 岁及以上」才创建广告后端(UMP 请求、广告 SDK 初始化、加载广告) | 见第 2、3 节 |
| 0.9.7 | 年龄题加「暂不回答」(安卓返回键同此);17 种语言数字统一用游戏字体 | 见第 2 节 |

## 2. 新增的本机数据:年龄段
| 数据 | 存放位置 | 用途 | 出设备? | 保留与删除 |
|---|---|---|---|---|
| 年龄段 `age_band`:under_13 / 13_15 / 16_17 / 18_plus / unknown(暂不回答) | user://profile.json | 决定是否启动广告和 UMP | 否 ✅(不上传,不进统计,不存生日) | 卸载或清除应用数据即删除;只有清除数据后才会再问 |

- 依据 Play 帮助 10787469:只在设备本地处理、不发送出设备的数据**无需**在「数据安全」里披露 📄。所以「数据安全」**不用改**。
- 年龄题出现的时机:
  - 新装:第 1 关胜利点「下一关」时;
  - 老档:下次进主页时;
  - 「预览付费商品」期间不问;
  - 只在能跑真实广告的安卓正式包里问。

## 3. 广告与目标受众(更新 0.8.0 第 6 节)
- 目标受众不变:13–15、16–17、18 岁及以上(主人 2026-11-25 #20 已定)。
- 0.8.0 写的「游戏里没有年龄询问」已不成立。现在的实际行为 ✅:
  - 选「18 岁及以上」:走原有 UMP → 同意 → 初始化广告 SDK → 加载激励广告。
  - 选 12 岁及以下、13–15、16–17、暂不回答,或还没回答:
    - 不创建广告后端,不发 UMP 请求,不调用 MobileAds.initialize,不加载、不展示广告;
    - 所有「看广告」入口隐藏或不可点,游戏照常免费玩;
    - 已买「永久免看广告」的照旧免费直接领奖。
- 「广告」申报:仍为**含广告**(成年玩家会看到激励视频)。
- TFCD、TFUA、最高广告内容分级:代码里仍不设置 ✅。广告只给自报 18 岁及以上的玩家,所以 G13(最高分级 T)不再紧迫,但 AdMob 后台设 T 仍无害。由统筹决定。

## 4. 隐私政策需要补的话(公示版由统筹更新)
现行隐私政策写的是「所有玩家在同意后可看激励广告」。建议补三处,中英各一份:

**第 1 节「存在你设备上的信息」加一条:**
- EN: Your age range, if you answer the age question (12 or under, 13–15, 16–17, 18 or over, or "prefer not to say"). It is used only to decide whether ads can be shown, and it never leaves your device.
- 中:年龄段(如果你回答了年龄题:12 岁及以下、13–15、16–17、18 岁及以上,或"暂不回答")。只用来决定能否显示广告,不会离开你的设备。

**第 2 节广告开头加一句:**
- EN: Ads are offered only to players who tell the game they are 18 or over. For everyone else, including players who prefer not to say, the game does not start Google's ads or consent SDK, so no ad-related data is collected; they keep playing for free.
- 中:只有告诉游戏自己 18 岁及以上的玩家才会看到广告。其他玩家(包括选择"暂不回答"的)游戏不会启动 Google 的广告和同意管理 SDK,因此不会收集任何广告相关数据,游戏照常免费玩。

**第 7 节「儿童」末尾加一句:**
- EN: Before any ad, the game asks for your age range; players under 18, and players who do not answer, never see ads.
- 中:显示任何广告之前,游戏会先询问你的年龄段;未满 18 岁或不回答的玩家不会看到广告。

## 5. 公示前待办(更新 0.8.0 第 7 节)
| 编号 | 事项 | 负责 | 状态 |
|---|---|---|---|
| G2 | 在 AdMob 发布 GDPR 消息和美国州法规消息 | 统筹 | ❓ |
| G3 | Play 商店信息里的「网站」填 tengda-games-studio.pages.dev,让 AdMob 能抓到 app-ads.txt | 统筹 | ❓ |
| G6 | GMA Next-Gen 1.4.0 与官方披露页「最新版」是否一致 | 我 + 统筹 | ❓ |
| G7 | 前台服务类型申报是否需要 | 统筹 | ❓ |
| G8 | 上架后在 AdMob 关联 Play 商店 | 统筹 | 上架后 |
| G9 | 开发者名称、联系地址、政策生效日期一致 | 统筹 | ❓ |
| G11 | 接入 GameAnalytics:要网络放行 gameanalytics.com,并拿到密钥;重写数据安全与隐私政策 | 主人决定 → 我 | 未接入 |
| G12 | Play 数据删除问题的最终答法 | 统筹 | ❓ |
| G13 | 最高广告内容分级 T | 统筹 | 可选 |
| G14 | 隐私政策补年龄题(第 4 节文字) | 统筹 | 新增 |
