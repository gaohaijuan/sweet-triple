# 甜蜜三连 Candy House Android:申报依据表 v1.0.1(code 44)

> 用途:给隐私政策、Play「数据安全」「广告 ID」「广告」「目标受众」各项申报提供依据。只写本版包里**实际启用**的内容。
> 本版写与 0.9.9(42)的差异。统计部分见 declaration_basis_0.9.8.md,但统计的启动条件以 0.9.9 为准:单独勾选,且仅 18 岁及以上。
> 标记:✅ = 已在包或代码里核实;📄 = 依据官方文档;❓ = 待统筹核对或决定。编写:2026-11-27。

## 0. 版本与包体
- 版本 1.0.1,versionCode 44。两包出自同一份源码(本地分支 release/1.0.1-44)。
- 上架候选(未签名):`C:\work\sweet-play-candidate-101\out\candy-house-v1.0.1-play-candidate-unsigned.aab`,包名 com.candyhouse.game,139787402 字节,SHA256 `58D38DBE284564CF3BDD9209DBF3CE912FEB6EC69ACE3077CDB0E86813334000` ✅
- QA 包:`C:\work\sweet-play-qa-101\out\candy-house-v1.0.1-qa.apk`,包名 com.candyhouse.game.qa,240334122 字节,SHA256 `B7EA526A5FA47072F20D3747C2AEEF37AB1A99FA0E36C022B24DEA2F7F5933FA` ✅
- 依赖与 43 相同:共 80 个 ✅(bundle dependencies.pb 对比)。
- 清单与 43 相比只少了 `MobileAdsInitProvider` 和三个 `ACCESS_ADSERVICES_*` 权限 ✅。启动时运行的 provider 只剩 FileProvider 和 androidx.startup(WorkManager、ProfileInstaller)。
- dex 里没有 Next-Gen 和 Poing ✅。从 AAB 取出的 15 套测试、QA 包里的 8 套测试全部通过 ✅。

## 1. 与 0.9.9(42)的差异
1. **广告 SDK 改为 Google Play Families 认证名单内的 `com.google.android.gms:play-services-ads:25.5.0`**(另有 play-services-ads-api 25.5.0),UMP 仍为 `com.google.android.ump:user-messaging-platform:4.0.0`。✅(bundle dependencies.pb)
   - 去掉了旧 Poing 插件和它带的 Next-Gen `com.google.android.libraries.ads.mobile.sdk:ads-mobile-sdk:1.4.0`。dex 里 Next-Gen 和 Poing 的标记都是 0 ✅,包里只有一套广告 SDK。
   - 依赖还带进来:
     - privacysandbox ads-adservices 1.0.0-beta05;
     - play-services-measurement-base / sdk-api 20.1.2:只是接口层,包里没有 Firebase;
     - guava、kotlinx-coroutines。
   - 自写原生桥 `com.candyhouse.bridge.CandyAds`(源码 android_bridge/CandyAds.java,随包编译)。只做三件事:UMP 同意和隐私选项;先设请求配置再初始化;激励广告的加载、展示、领奖回调。
2. **启动时不运行任何广告 SDK 组件** ✅:
   - 用 `tools:node="remove"` 去掉了 play-services-ads 自带的 `MobileAdsInitProvider`。QA 日志 `ADS launch init_provider_present=false`。
   - 也去掉了 `ACCESS_ADSERVICES_AD_ID`、`ACCESS_ADSERVICES_ATTRIBUTION`、`ACCESS_ADSERVICES_TOPICS`(Privacy Sandbox)三个权限。
   - 广告 SDK 只在下面两种情况下才由游戏显式初始化:答了 18 岁及以上;或青少年判定合格并满足同意条件。
3. **13–17 岁受限激励广告**:规则表 data/teen_rules.json,见第 3 节。
4. 其余不变:年龄题(含暂不回答)、统计单独同意并且仅 18 岁及以上、删除凭据、返回键、数字字体。

## 2. 清单与权限(与 42 对比,以本版 cand101v 的清单对比为准)
- 新增 play-services-ads 的组件:
  - `com.google.android.gms.ads.AdActivity`、`AdService`(service,exported=false)、`NotificationHandlerActivity`、`OutOfContextTestingActivity`;
  - `OPTIMIZE_INITIALIZATION` / `OPTIMIZE_AD_LOADING` 两个 flag;
  - `uses-library android.ext.adservices`(required=false)。
- 去掉:
  - Next-Gen 的 AdActivity;
  - Poing 的 10 个插件注册;
  - `READ_BASIC_PHONE_STATE`、`android.permission.AD_ID`(Next-Gen 带的)。
- `com.google.android.gms.permission.AD_ID` 仍在(来自 play-services-ads-identifier),只给成人使用;青少年的请求是 CHILD 待遇,不传 AAID。📄 6219315
- 广告相关的启动项:`MobileAdsInitProvider` 已去掉 ✅。剩下的 androidx.startup 只有 WorkManager 和 ProfileInstaller。

## 3. 13–17 岁受限激励广告
- 一手依据:
  - Play「目标受众和内容」(answer/9867159):13–15、16–17 岁"may be considered to include children in some locales";给儿童放广告只能用 Families Self-Certified Ads SDK。
  - 认证名单(answer/12955712):Google AdMob `com.google.android.gms:play-services-ads` 19.0.0 及以上。
  - AdMob 6219315:CHILD 待遇下 AAID 不传,第三方请求关闭,不个性化,不再营销。
- 本版做法 ✅(gma_backend.gd、eligibility.gd、CandyAds.java;测试 gma_backend_tests、eligibility_tests):
  - 地区 = SIM 国家与当前网络国家一致。多卡、缺失、冲突、漫游都算未知 → 关闭。不用语言、时区或结算国。
  - 青少年请求:`setAgeRestrictedTreatment(CHILD)` + `MAX_AD_CONTENT_RATING_G`,在 `MobileAds.initialize` 之前设好。每次加载前读回,不对就不加载。
  - UMP 的 `setTagForUnderAgeOfConsent` 按地区行单独设置。
  - 能加载必须同时满足:UMP `canRequestAds`;GDPR 适用时 TCF 第 1 项用途已同意。拒绝或撤回后不加载,已缓存的广告丢弃。
  - 回到前台时重新判定;失去资格就丢弃缓存的广告。
- 本版开放的行(其余都关闭):
  | 地区 | 13–15 | 16–17 | UMP 低龄标记 | 依据 |
  |---|---|---|---|---|
  | 英国 gb | 开 | 开 | 两档都为 false | DPA 2018 s9(信息社会服务 13 岁可自行同意);ICO:广告所用的设备存取需同意,情境广告也一样,所以要求 UMP + TCF 第 1 项;AADC:默认关闭画像,对应 CHILD;Play Families:用认证 SDK |
  | 丹麦 dk | 关 | 关(待核) | — | Databeskyttelsesloven §6(2)–(3):同意年龄 15 岁,13–15 档跨线 |
- 待核(本版关闭):其余欧经区国家按各国 GDPR 第 8 条年龄和当地其他限制逐行核一手法源;美国(纽约等州法管到未满 18 岁,SIM 只能判到国家);印度(DPDP 未满 18 岁为儿童);其他市场。

## 4. 数据安全(在 0.9.8 / 0.9.9 建议的基础上)
- 广告:play-services-ads 的数据披露请按 Google 官方页面填写 📄(https://developers.google.com/admob/android/privacy/play-data-disclosure)。和 Next-Gen 的披露页不同,❓ 请统筹逐项对照。
- 青少年:CHILD 待遇不传 AAID。
- 「广告 ID」声明:仍为"使用",用途是广告(成人)。

## 5. 隐私政策需要补的话(在 0.9.8 第 5 节文字基础上修改)
**第 2 节广告,把"只有 18 岁及以上的玩家才会看到广告"一句改为:**
- EN: Ads are offered to players who tell the game they are 18 or over. In regions where our rules allow it (currently the United Kingdom), players aged 13 to 17 may also be offered rewarded ads, and only with Google's child-directed treatment: no personalized ads or remarketing, no advertising ID, family-safe (G-rated) ads only, and only after the consent Google's message asks for. Everyone else, including players under 13 and players who prefer not to say, gets no ads and no ad SDK, and keeps playing for free.
- 中:选择 18 岁及以上的玩家可以看到广告。在我们的规则允许的地区(目前为英国),13–17 岁的玩家也可能看到激励广告,但只会按 Google 的儿童待遇处理:不个性化、不再营销、不使用广告 ID,只放适合全年龄(G 级)的广告,并且要先给出 Google 消息要求的同意。其他玩家(包括 12 岁及以下和选择"暂不回答"的)不会看到广告,也不会启动广告 SDK,游戏照常免费玩。

**第 7 节「儿童」把末句改为:**
- EN: Before any ad, the game asks for your age range. Players under 13, players who do not answer, and players aged 13 to 17 outside the regions above never see ads; play statistics never include your age range.
- 中:显示任何广告之前,游戏会先询问你的年龄段。12 岁及以下、不回答的玩家,以及上述地区以外的 13–17 岁玩家不会看到广告;游戏数据统计从不包含你的年龄段。
