# 甜蜜三连 Candy House Android:申报依据表 v0.9.8(code 41)

> 用途:给隐私政策、Play「数据安全」「广告 ID」「广告」「目标受众」各项申报提供依据。只写此版本包里**实际启用**的内容。
> 本版写与 0.9.7(40)的差异。没提到的部分与 declaration_basis_0.9.7.md、declaration_basis_0.8.0.md 相同:广告 SDK、权限、购买、邮件、IARC。
> 标记:✅ = 已在包或代码里核实;📄 = 依据官方文档;❓ = 待统筹核对或决定。
> 编写:2026-11-27。GameAnalytics 凭据只在打包副本里写入,仓库和本文都不含其值。

## 0. 版本与包体
- 未签名 AAB:`C:\work\sweet-play-candidate-098\out\candy-house-v0.9.8-play-candidate-unsigned.aab`。
  - 144964787 字节,SHA256 BC2D0A916F6934130201348379FD0C9A64056C33D51DFFE7D78A04669351056B。
  - versionCode 41,versionName 0.9.8,正式 AdMob 应用 ID。
- QA APK:`C:\work\sweet-play-qa-098\out\candy-house-v0.9.8-qa.apk`。
  - 246146231 字节,SHA256 41573B73B849251F8D946D7CAF5FEDD47C6BBE25DA7CBB925AAC9954CEA7840C。
  - com.candyhouse.game.qa,0.9.8-qa;示例应用 ID 和测试单元;调试密钥;可调试;与正式包同一个 GA 游戏,build 标 0.9.8-qa。
- 清单与 40 相比多两项 ✅,都来自 GameAnalytics:
  - `meta-data org.godotengine.plugin.v2.GameAnalyticsAndroid`(Godot 插件注册);
  - `service com.gameanalytics.sdk.errorreporter.GameAnalyticsExceptionReportService`:JobService,权限 BIND_JOB_SERVICE,独立进程 `:gameAnalyticsExceptionReporter`;不是前台服务,没有新增权限。本游戏关闭了错误上报(setEnabledErrorReporting(false))。
- 依赖与 40 相比 ✅(bundle 的 dependencies.pb):
  - 新增 `com.gameanalytics.sdk:gameanalytics-android:7.2.0`;
  - `com.google.android.gms:play-services-appset` 由 16.0.1 升到 16.0.2(被 GameAnalytics 带上来)。❓ 说明 GameAnalytics 可能读 App Set ID,用 QA 详细日志确认。
- 原生库:原有 4 个与 40、27 逐字节相同,0.7.3 符号包照用 ✅。新增 `lib/arm64-v8a/libGodotGameAnalytics.so`(824384 字节),GameAnalytics 没有提供它的调试符号,Play 可能对它提示缺符号,可忽略。
- 统计凭据:包内 data/analytics.json 两个字段都有(长度 32 / 40)✅;仓库里为空 ✅。

## 1. 与 0.9.7(40)的差异
1. 修复年龄题上按安卓返回键会退出游戏(红米 40)✅。不涉及数据。
2. 首发接入 GameAnalytics 数据统计,见第 2–5 节。

## 2. GameAnalytics:版本与启动
- 版本 ✅:
  - Godot 插件 3.2.0(官方 GDExtension,addons/GameAnalytics),原生库只有 arm64-v8a;
  - Android SDK `com.gameanalytics.sdk:gameanalytics-android`,包内实际解析版本 **7.2.0** ✅(bundle dependencies.pb)。
  - 32 位设备(armeabi-v7a)没有这个库,不统计 ✅。
- 首个联网时点 ✅(scripts/services/analytics.gd、popups.privacy、tests/analytics_tests.gd 150 项):
  - 首次启动弹窗点「同意并继续」之后才 init。弹窗里多一行说明:"我们会统计关卡进度、广告和购买结果等游戏数据(随机 ID,不含姓名和联系方式),用于改进游戏;可在设置中关闭。" 17 种语言都有,不新增弹窗。
  - 同意前、点「不同意」:SDK 不被调用,不联网。
  - 与年龄无关:12 岁及以下、13–15、16–17、18+、暂不回答、还没回答,统计行为完全一样。年龄档、生日都不发给 GameAnalytics;测试检查所有发出的调用里没有年龄字段。
  - 41 之前已同意旧版政策的存档(只有内测机)不统计,也不补弹。
- init 顺序 ✅:
  1. `useRandomizedId(true)`:用随机安装 ID,不用广告 ID 作 user_id;
  2. `setEnabledErrorReporting(false)`:不自动上报错误;
  3. `configureBuild(版本号)`;
  4. `init(key, secret)`。
  - FPS、内存、硬件健康统计都没开。QA 包另开 SDK 的信息日志和详细日志,供 logcat 取证。
- 关闭 ✅:
  - 设置里「数据统计」开关:关 = `setEnabledEventSubmission(false)`,立即停止并存档;关着重启时 SDK 不启动。
  - 卸载或清除数据后,本机统计 ID 消失。
- 删除 ✅:「联系我们」显示「统计 ID」,邮件自动带上该 ID;玩家可据此要求删除。处理流程见第 5 节 G12。

## 3. 发给 GameAnalytics 的内容
| 类别 | 内容 | 依据 |
|---|---|---|
| 我们发的事件 | 关卡开始 / 完成(星数)/ 失败;输掉的原因;复活;每关用的道具数;过关后的金币余额;道具使用;糖果屋摆放;激励广告展示和领奖(位置名);内购(商品 ID、价格、币种) | analytics.gd ✅ |
| SDK 自带 | 会话开始与时长、会话序号;设备型号、厂商、系统版本、平台、SDK 版本、应用 build、语言、网络类型、时间戳 | 📄 GameAnalytics 事件格式;❓ 请用 QA 包详细日志逐字段核对 |
| 标识 | GameAnalytics 随机安装 ID(user_id)、会话 ID | ✅ useRandomizedId(true);❓ 详细日志里确认没有 google_aid 等广告 ID 字段 |
| 大致位置 | GameAnalytics 按 IP 推算国家 | 📄;❓ 统筹按 GA 条款核对 IP 是否保存 |
| 不发 | 姓名、邮箱、通讯录、精确位置、年龄段、生日、购买凭证 | ✅ |

## 4. Play「数据安全」建议改法(统筹核定后填写)
- 「是否收集或分享数据」:是。原来只有 Google 广告 SDK(18+ 玩家)。
- 新增收集项。都**不分享**,只用于**分析**,传输时加密(HTTPS):
  | Play 数据类型 | 对应内容 | 必需 / 可选 |
  |---|---|---|
  | 应用活动 › 应用互动 | 关卡、道具、装修、广告结果事件,会话 | 可选(设置可关)❓ |
  | 应用信息和性能 › 其他应用性能数据 | 会话时长、设备型号、系统版本等 | 可选 ❓ |
  | 设备或其他 ID | GameAnalytics 随机安装 ID | 可选 ❓ |
  | 财务信息 › 购买记录 | 内购事件(商品、价格、币种) | 可选 ❓ |
  | 位置 › 大致位置 | 按 IP 推算国家 ❓ | 可选 ❓ |
- 「用户可以要求删除数据」:可以,方式是邮件附统计 ID(G12)。
- 「广告 ID」声明:不变,仍是 Google 广告 SDK 用于广告。如果详细日志显示 GameAnalytics 也读了广告 ID,要加上用途「分析」❓。

## 5. 隐私政策需要补的话(公示版由统筹更新;含 0.9.7 的年龄部分)
### English
**Section 1, "Information stored on your device", add:**
- Your age range, if you answer the age question (12 or under, 13–15, 16–17, 18 or over, or "prefer not to say"). It is used only to decide whether ads can be shown, and it never leaves your device.

**Section 2, ads, first paragraph, add:**
- Ads are offered only to players who tell the game they are 18 or over. For everyone else, including players who prefer not to say, the game does not start Google's ads or consent SDK, so no ad-related data is collected. They keep playing for free.

**New section, "Play statistics (GameAnalytics)":**
- To understand how the game is played and improve it, the game uses GameAnalytics, which processes this data on our behalf.
- Nothing is sent until you tap "Agree and continue" on the first-launch screen, which mentions it. If you decline, nothing is sent.
- You can turn it off at any time in Settings › Play statistics; sending stops at once.
- What is sent:
  - game events: levels started, completed (with stars) or failed, revives, boosters used, decorations placed, rewarded-ad results, and in-app purchases with product, price and currency;
  - when sessions start and how long they last;
  - device information: model, manufacturer, operating system version, app version, language and connection type;
  - a random ID created for this installation.
- GameAnalytics estimates your country from your IP address.
- It does not receive your name, email address, contacts, precise location, age range or date of birth.
- To have the statistics for your installation deleted, use Settings › Contact us. The email includes your statistics ID.

**Section 7, "Children", add at the end:**
- Before any ad, the game asks for your age range; players under 18, and players who do not answer, never see ads. Play statistics never include your age range.

### 中文
**第 1 节「存在你设备上的信息」加一条:**
- 年龄段(如果你回答了年龄题:12 岁及以下、13–15、16–17、18 岁及以上,或"暂不回答")。只用来决定能否显示广告,不会离开你的设备。

**第 2 节广告开头加一句:**
- 只有告诉游戏自己 18 岁及以上的玩家才会看到广告。其他玩家(包括选择"暂不回答"的),游戏不会启动 Google 的广告和同意管理 SDK,因此不会收集任何广告相关数据,游戏照常免费玩。

**新增一节「游戏数据统计(GameAnalytics)」:**
- 为了解游戏的玩法情况并改进游戏,我们使用 GameAnalytics 代我们处理以下数据。
- 你在首次启动页面点「同意并继续」之前,不会发送任何数据;页面上有相应说明。点「不同意」也不会发送。
- 你可以随时在「设置 › 数据统计」关闭,关闭后立即停止发送。
- 发送的内容:
  - 游戏事件:关卡开始、完成(含星数)或失败,复活,使用道具,摆放装饰,激励广告结果,内购的商品、价格和币种;
  - 每次游戏的开始时间和时长;
  - 设备信息:型号、厂商、系统版本、游戏版本、语言、网络类型;
  - 本次安装生成的随机 ID。
- GameAnalytics 会根据 IP 地址推算你所在的国家。
- 不会发送你的姓名、邮箱、通讯录、精确位置、年龄段或生日。
- 如需删除本次安装的统计数据,请通过「设置 › 联系我们」发邮件,邮件会自动带上你的统计 ID。

**第 7 节「儿童」末尾加一句:**
- 显示任何广告之前,游戏会先询问你的年龄段;未满 18 岁或不回答的玩家不会看到广告。游戏数据统计从不包含你的年龄段。

## 6. 公示前待办(更新)
| 编号 | 事项 | 负责 | 状态 |
|---|---|---|---|
| G2 | AdMob 欧洲 / 美国州法规消息 | 统筹 | 已发布(统筹 11-27) |
| G3 | 商店网站栏、app-ads.txt | 统筹 | 已完成(统筹 11-27) |
| G7 | 前台服务声明:41 加了 GameAnalytics,按包内清单重新看 | 统筹 | ❓ 见第 0 节清单差异 |
| G9 | 公开政策版本号随 41 更新,并补第 5 节文字 | 统筹 | 待办 |
| G11 | 接入 GameAnalytics | 我 | 本版完成 |
| G12 | 数据删除:玩家邮件附统计 ID → 统筹在 GameAnalytics 后台或经 GameAnalytics 支持按 ID 删除;Play 删除问题按此回答 | 统筹 | ❓ 核对 GameAnalytics 删除流程和数据保留期 |
| G14 | 隐私政策补年龄题和统计(第 5 节) | 统筹 | 待办 |
| G15 | 数据安全按第 4 节更新 | 统筹 | 待办 |
