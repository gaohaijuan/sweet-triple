# 甜蜜三连 Candy House Android:申报依据表 v0.8.0(code 32)

> 用途:给隐私政策、Play「数据安全」「广告 ID」「广告」「内容分级」「目标受众」各项申报提供依据。只描述此版本包里**实际启用**的内容。
> 状态:草案,未在官网或 Play 公示。每个新的候选版本都要复核本表,并另存一份新版本。
> 标记:✅ = 已在包或代码里核实;📄 = 依据 SDK 官方文档;❓ = 待查或待决定。
> 编写:2026-11-25(0.8.0 版在 0.7.9 版基础上复核;0.7.9 / 31 已由统筹 15:01 签名进内测并挂好符号;更早的见 declaration_basis_0.7.9.md 等)

## 与 0.7.9(31)的差异

- 只改了玻璃罩的画法(游戏画面),用户反馈"罩子的后边框压在方块上":
  - 罩子底座的后半圈画到甜点后面;
  - 整个罩子连同顶上的徽章收在自己的方块里,不再盖住旁边和后一排的方块。
- 改动的文件:scripts/game/tile_view.gd;新增 assets/ui/cloche_back.png、cloche_front.png(由原 cloche_glass.png 沿底座椭圆切成前后两半,不重画);新增测试 tests/cloche_view_tests.gd(12 项)✅。
- 包内逐项比对 31 和 32(1766 / 1770 项):
  - 新增 4 项:两张图片和它们的 .import;
  - 改变 tile_view.gdc、project.binary(版本号)、uid_cache.bin、assets.sparsepck(文件目录)、classes.dex 与 baseline.prof(版本号)、清单;
  - 另有 10 个场景(app、game 和 AdMob 插件自带的 8 个示例场景),源文件逐字节相同,只有 Godot 导出时随机生成的 node_ids 不同 ✅。
- 清单 313 行只有 versionCode、versionName 不同 ✅;四个原生库与 0.7.3 起逐字节相同,0.7.3 符号包照用 ✅;无 GameAnalytics ✅。
- 不涉及数据收集、权限或 SDK,对数据申报无影响。

## 与 0.7.6 的差异(含 0.7.7、0.7.8、0.7.9)

- SDK、版本、权限与 0.7.6 **完全相同**:bundletool 导出的清单 313 行与 0.7.7 逐行一致,只有 versionCode、versionName 不同 ✅;四个原生库与 0.7.3 起逐字节相同 ✅;无 GameAnalytics ✅。
- 0.7.7(G1 完成):data/legal.json 写入已公示的四个网址:隐私政策 https://tengda-games-studio.pages.dev/games/candy-house/privacy/zh/、privacy/en/,用户协议 https://tengda-games-studio.pages.dev/games/candy-house/terms/zh/、terms/en/;客服邮箱不变。简体、繁体中文打开中文页,其余 15 种语言打开英文页。首次启动弹窗显示两个链接,设置里的两项直接打开网页 ✅(tests/legal_links_tests.gd,在包内导出的脚本上实际点击核对网址)。
- 0.7.8:阿拉伯语首次启动弹窗"同意 / 不同意"按钮画面错位(点画面上的"不同意"左半边会触发"同意")已修复(kit.gd 按钮固定左到右排版,阿语按钮顺序不变)✅。
- 0.7.9:繁体中文约 20 处简繁转换遗漏(後、並、遊戲、餘、乾、裡、櫃等)已改。
- 以上都不涉及数据收集、权限或 SDK,对数据申报无影响。

## 0. 版本与包体

| 项 | 值 | 依据 |
|---|---|---|
| 包名 / 版本 | com.candyhouse.game / 0.8.0 / versionCode 32 | ✅ bundletool dump manifest |
| AAB | candy-house-v0.8.0-play-candidate-unsigned.aab,144568531 字节,SHA256 067D9809129BAB9C3A092C7E096EA254C904D7E7020CFAEBF04CDE3D0194049D | ✅ |
| minSdk / targetSdk | 24 / 36 | ✅ 清单 |
| CPU 架构 | arm64-v8a、armeabi-v7a | ✅ 包内 lib/ |
| 签名 | Play 管理应用签名;上传证书 SHA-256 18:E2:0F:BC:A9:94:A0:F3:9D:E9:3C:E4:A9:0D:C4:F9:7A:F2:54:83:31:1E:C9:06:04:A9:4C:91:0A:D6:42:39(统筹 2026-11-25 在 Play 管理中心核对,与 0.5.2 上传证书一致) | 统筹 |

## 1. 包内实际启用的 SDK

| SDK / 库 | 版本 | 作用 | 依据 |
|---|---|---|---|
| Google Mobile Ads(GMA Next-Gen SDK)`com.google.android.libraries.ads.mobile.sdk:ads-mobile-sdk` | 1.4.0 | 只有激励视频(单元 ca-app-pub-9619339310682073/6117595368),没有插屏和横幅 | ✅ 清单合并报告;dex 中有 com/google/android/gms/ads;data/ads_store.json 中没有插屏单元 |
| Google User Messaging Platform(UMP) | 4.0.0 | 欧洲等地区的同意表单、隐私选项 | ✅ dex 中有 com/google/android/ump;Gradle 缓存只有 4.0.0 |
| Poing Godot AdMob 插件 | 5.1.0 | 连接 Godot 与广告 SDK | ✅ addons/admob |
| Google Play 结算库 `com.android.billingclient:billing(-ktx)` | 9.1.0 | 应用内购买 | ✅ 清单合并报告 |
| GodotGooglePlayBilling 插件 | 3.3.0 | 连接 Godot 与结算库 | ✅ |
| androidx.work:work-runtime | 2.7.0 | SDK 依赖带入的后台任务库 | ✅ 清单合并报告 |
| com.google.firebase.encoders | — | SDK 依赖带入的编码工具类,**不是** Firebase 服务 | ✅ dex 中只有 encoders 包;measurement 类为 0 |

**不在包内的内容(已核实):**
- 统计 SDK:GameAnalytics、Firebase Analytics 均为 0 个类 ✅。GameAnalytics 已在仓库接好,但本包未带,原因是本地网络拦截了它的下载地址。今后接入的版本必须另行复核本表和隐私政策。
- 广告聚合:AppLovin、Meta、Unity、Vungle、ironSource、Pangle、Mintegral、InMobi、Chartboost、Fyber、BidMachine、maio、Moloco、myTarget、PubMatic、LINE 共 16 家,dex 中全部为 0 ✅。插件目录里虽有这些适配器的 aar,但未启用。
- 自建服务器、账号登录、游戏脚本里的 HTTP 请求:都没有 ✅(scripts/ 中没有 HTTPRequest 或 HTTPClient)。

## 2. 数据流(谁收集、去哪、做什么)

### 2.1 游戏自身:只存本机,不出设备

| 数据 | 存放位置 | 用途 | 出设备? | 保留与删除 |
|---|---|---|---|---|
| 进度、星级、金币、道具、体力、签到、宝箱、礼包、装修 | user://profile.json、user://progress.json | 游戏运行 | 否 ✅ | 卸载或清除应用数据即删除 |
| 设置(音乐、音效、震动、语言)、是否同意隐私提示(privacy_accepted) | 同上 | 游戏运行 | 否 ✅ | 同上 |
| 每日看广告次数(ads_today、daily_coin_ad) | 同上 | 执行每日上限 | 否 ✅ | 同上 |
| 已购商品(purchases)、no_ads(永久免看广告)标记 | 同上 | 发放商品 | 否 ✅ | 同上;永久商品可通过"恢复购买"找回 |
| 订单凭证的 SHA-256 → 商品 ID(purchase_receipts) | 同上 | 防止同一订单重复发放;不存凭证原文 | 否 ✅(purchase_service.gd:182) | 同上 |
| user://iap_tokens.json(旧格式) | 只读 | 从旧内测版迁移时读取 | 否 | 正式首发的新安装不会有这个文件 ❓确认迁移后是否删除 |

依据:Play 帮助 10787469,"只在设备本地处理、不发送出设备的数据无需披露"。📄

### 2.2 Google 移动广告 SDK(Next-Gen 1.4.0)

| 数据类型 | Play 表单类别 | 收集 | 共享 | 用途 | 依据 |
|---|---|---|---|---|---|
| IP 地址(可推算大致位置) | 位置 › 大致位置 | 是 | 是(Google) | 广告、分析、防欺诈 | 📄 GMA Next-Gen 披露页。包内没有 ACCESS_COARSE_LOCATION ✅,所以只有通过 IP 推算的位置 |
| 应用启动、点击、视频观看等互动 | 应用活动 › 应用内互动 | 是 | 是 | 同上 | 📄 |
| 启动时间、卡顿率、耗电等性能 | 应用信息和性能 › 诊断信息 | 是 | 是 | 同上 | 📄 |
| Android 广告 ID、应用集 ID | 设备或其他 ID | 是 | 是 | 同上 | 📄;清单中有两项 AD_ID 权限 ✅ |
| "已登录账号相关的其他标识符(如适用)" | 个人信息 › 用户 ID? | ❓ | ❓ | — | 📄 官方表格写"如适用"。本游戏没有登录,是否申报待统筹按 AdMob 帮助确认 |

- **传输加密**:是(TLS)📄
- **可选还是必需**:按必需申报。Play 规定,只有所有地区的所有用户都能选择退出时才能填"可选";欧洲的同意只影响个性化,不能关闭收集 📄
- **是否属于临时处理**:❓ Google 未说明;用于广告画像的数据不能算临时处理 📄,建议不勾选
- **版本差异**:❓ 披露页只描述"最新版本"的 GMA Next-Gen SDK,本包是 ads-mobile-sdk 1.4.0。须确认一致,或升级插件和 SDK 后再复核
- **广告 ID 申报**:使用广告 ID → 是;用途:广告或营销、分析、防欺诈与安全(经由 SDK)
- **广告申报**:含广告 → 是(只有激励视频,由玩家主动点击)

### 2.3 UMP 4.0.0(同意管理)

- **行为**:首次请求广告前,先向 UMP 查询同意状态;状态为"需要"且有表单时显示表单 ✅(admob_backend.gd:37–57、76–85)。设置页的"隐私选项"只在 UMP 要求时出现 ✅(popups.gd:216)。
- **当前后台状态**(统筹 2026-11-25 只读核对):GDPR 和美国州法规两类消息都**没有发布**,所以表单不会出现 ❓→ **公示前必须发布**。
- **数据**:官方披露页没有单独列出 UMP 的数据 ❓。它的同意请求随广告 SDK 一起与 Google 通信,建议并入 2.2 申报。

### 2.4 Google Play 结算库 9.1.0

| 数据 | 谁处理 | 游戏是否拿到 | 申报建议 | 依据 |
|---|---|---|---|---|
| 支付方式、卡号 | Google Play | 否 | 不申报"用户付款信息"。条件是:应用从不访问这些信息,且由支付服务直接向用户收集 | 📄 Play 帮助 10787469 |
| 订单信息(商品 ID、凭证、签名) | Play 返回给本机游戏 | 是,但只在本机校验并存哈希,不出设备 ✅ | 按"仅本机处理"不申报"购买记录" | 📄 本机处理无需披露 ❓请统筹按 Play 表单最终确认 |

- 永久商品:no_ads、starter、limited 只确认、不核销;金币类消耗型商品核销 ✅(九项商品统筹已启用)。
- 价格从 Play 实时查询;游戏不出售随机物品。

### 2.5 权限与来源(清单合并报告)

| 权限 | 来源 | 游戏用途 |
|---|---|---|
| INTERNET、ACCESS_NETWORK_STATE、android.permission.AD_ID | poing-godot-admob-ads-release.aar | 广告、结算联网 |
| com.google.android.gms.permission.AD_ID、READ_BASIC_PHONE_STATE | ads-mobile-sdk 1.4.0 | SDK 自用;游戏代码不使用 |
| com.android.vending.BILLING | billing 9.1.0 | 内购 |
| WAKE_LOCK、FOREGROUND_SERVICE | work-runtime 2.7.0 | SDK 后台任务;游戏不启动前台服务。❓targetSdk 36 下 Play 管理中心是否要求前台服务类型申报,待统筹看后台提示 |
| VIBRATE | Godot 模板 | 震动反馈(设置里可关) |
| com.candyhouse.game.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION | androidx.core 1.15.0 | 应用内部签名级权限 |

没有危险权限:定位、相机、麦克风、通讯录、存储均无 ✅。

### 2.6 玩家主动发邮件(0.7.3 新增入口)

| 数据 | 谁收到 | 用途 | 依据 |
|---|---|---|---|
| 玩家的邮箱地址、邮件内容 | 我们(tengdagames@gmail.com) | 回复和处理客服问题 | 游戏只调用 `mailto:` 打开手机上的邮件应用,由玩家自己决定发不发;游戏本身不收集、不传输 ✅(popups.gd `contact()`) |

- 隐私政策草案 2 已写明(第 5、6、9 节):只用于回复,不用于广告,不出售不共享,处理完删除,可随时要求删除;保留期限 ❓待定。
- Play 数据安全表单:邮件由玩家在应用外的邮件应用中发送,应用本身不收集。❓统筹按 Play 帮助最终判断是否需要申报。

## 3. 保留与删除依据

- **我们**:没有服务器,不持有游戏数据;只会收到玩家主动发来的客服邮件(见 2.6)。删除请求时可如实答复"无可删除的服务器数据",并说明本机数据可通过卸载或清除数据删除。
- **Google 广告数据**:按 Google 的保留政策处理;用户可以在 Android 设置中重置或删除广告 ID。📄
- **Play 表单"是否提供删除请求方式"**:❓ 统筹决定。建议如实填写:开发者不持有数据,邮箱可以咨询。

## 4. 同意与联系入口(0.8.0 现状,与 0.7.9 相同)

| 入口 | 现状 | 公示前要做的 |
|---|---|---|
| 首次启动"温馨提示"弹窗 | 写着"请阅读并同意《用户协议》和《隐私政策》",文字下方有"用户协议 / 隐私政策"两个链接(点开浏览器,不算同意),再下面是"不同意 / 同意并继续" ✅ | — (G1 已完成) |
| 设置 › 联系我们 | 弹出客服邮箱,可发邮件或复制 ✅ | — |
| 设置 › 用户协议 / 隐私政策 | 直接用浏览器打开已公示的网页(中文或英文)✅ | — (G1 已完成) |
| 设置 › 隐私选项 | UMP 要求时出现,能打开 Google 的隐私选项表单 ✅ | 需要先在 AdMob 发布消息(G2) |
| 设置 › 恢复购买 | 已有 ✅ | — |
| UMP 同意表单 | 代码已接;后台没有已发布的消息,所以不会出现 | **G2** |
| 联系邮箱 | tengdagames@gmail.com(listing.md、游戏内设置 › 联系我们)✅ | — |

## 5. 内容分级(IARC 问卷)答题依据

| 问题方向 | 建议答案 | 依据 |
|---|---|---|
| 类别 | 游戏(益智或休闲) | 三消堆叠玩法 + 装修 |
| 暴力、血腥、恐怖 | 无 | 画面只有甜点方块、家具、房间;没有角色对抗 ✅(scripts/ 中没有 boss 战逻辑;第 50、100 关的 boss 只是数据标记,游戏里只显示"困难"/"超难"难度标签) |
| 性、裸露 | 无 | — |
| 粗俗语言、歧视 | 无 | 17 种语言文本都只有界面和关卡文字 |
| 毒品、酒精、烟草 | 无 | 只有糖果甜点 ❓美术中是否有酒心类甜点,请统筹看商店截图后确认 |
| 真钱赌博、模拟赌博 | 无 | 没有老虎机、转盘、赌场 |
| 随机物品 | 有随机,但**不能用钱买** | 免费的随机奖励共三处,都要靠玩游戏达成,开出后立即固定:星星宝箱(集满 30 星,profile.open_chest,随机 1 种道具)✅、三星宝箱(关卡三星,profile.claim_perfect_chest,随机道具种类)✅、失败补偿礼物(profile.pick_gifts,随机道具种类)✅。看广告或免看广告的“双倍”是把已经展示的奖励再发一份,不会重新抽取 ✅(popups.reward)。9 项内购的内容全部固定,profile.grant_paid 中没有随机 ✅;“抽奖或战利品箱可用真钱购买”→ 否(统筹已据此提交 IARC 更正) |
| 用户互动、聊天、用户生成内容 | 无 | 没有账号、聊天、分享或排行榜 |
| 分享用户位置 | 否 | 没有定位权限 |
| 数字商品购买 | 是 | 9 项一次性商品,USD 0.99–99.99 |
| 不受限制的网络访问(浏览器) | 否 | — |
| 广告 | 是 | 只有激励视频 |
| 预计结果 | 3+ / Everyone 级别 | ❓以 IARC 出具结果为准 |

> 注意:IARC 分级只评**内容**是否适合某个年龄,不代表目标玩家。即使分级是 3+,目标受众仍按第 6 节的决定填写 13 岁及以上,两者不要互相推导。

## 6. 目标受众(已定:13 岁及以上)

**决定**:主人 2026-11-25(#20)确认目标玩家为 13 岁及以上。Play「目标受众和内容」应勾选 13–15、16–17、18 岁及以上三档,不勾选 12 岁及以下各档。

**不做的推断**:
- 不能由此认定所有玩家都已成年:13–17 岁属于目标玩家,游戏里没有年龄询问,也不知道任何玩家的年龄。
- 不能拿第 5 节的 IARC 分级(内容)来推导目标受众,反过来也不行。

**广告的年龄处理:只写 0.8.0 包里的实际配置**

| 项 | 0.8.0 实际情况 | 依据 |
|---|---|---|
| 面向儿童处理(TFCD) | 代码没有设置 ✅。目标受众不含 12 岁及以下,本游戏不是面向儿童的应用,因此不设 | scripts/services/admob_backend.gd、ad_service.gd 中没有 RequestConfiguration 调用 |
| 未满同意年龄处理(TFUA) | 代码没有设置 ✅。游戏不收集年龄,无法按单个玩家标记 | 同上;UMP 请求使用默认 ConsentRequestParameters |
| 最高广告内容分级 | 代码没有设置 ✅;AdMob 后台屏蔽控件的当前值 ❓统筹核对 | 同上 |
| 个性化广告同意 | 欧洲经济区、英国、瑞士由 UMP 同意表单处理(要先在 AdMob 发布 GDPR 消息,G2);美国部分州由 Google 的州法规消息处理(G2) | admob_backend.gd 先更新同意信息、必要时显示表单,再请求广告 ✅ |

**建议(待统筹和主人核定,不代替决定)**:
- 因为 13–17 岁属于目标玩家,把最高广告内容分级设为 **T(青少年)或更低**。可在 AdMob 屏蔽控件里设置,不用出包;如果要写进代码(RequestConfiguration 的 max_ad_content_rating),需要出新候选包(G13)。
- 各地区对未成年人数据和广告同意的年龄要求不同,以 UMP 消息和 AdMob 后台在各地区的实际配置为准,不在游戏里假定玩家年龄。
- 商店素材与文案保持中性(目前没有"适合儿童"之类的说法 ✅)。"商店信息是否可能无意中吸引儿童"仍由统筹判断。

| 维度 | 事实(留作复核) |
|---|---|
| 玩法 | 点选三消、100 关、装修糖果屋;规则简单,难关需要思考 |
| 美术 | 粉色马卡龙、甜点、卡通家具、明亮配色 ❓有没有儿童或动物角色,统筹看截图确认 |
| 实际变现 | 激励视频 7 个入口,每日有上限;内购最高 USD 99.99;永久免看广告 USD 2.99 |

## 7. 公示前待办

| 编号 | 事项 | 负责 |
|---|---|---|
| G1 | ~~网址~~ 已完成(2026-11-25,0.7.7 起):四个网址已公示(统筹核验 HTTP 200、正文与定稿一致),游戏内首次启动和设置的跳转已核对 | 已完成 |
| G2 | 在 AdMob 发布 GDPR 消息和美国州法规消息 | 统筹 |
| G3 | app-ads.txt 已上线:https://tengda-games-studio.pages.dev/app-ads.txt 返回 200,内容 `google.com, pub-9619339310682073, DIRECT, f08c47fec0942fa0`(2026-11-25 核对)。还需 Play 商店信息里的"网站"填同一域名,AdMob 才能抓到 | 统筹核对网站栏 |
| G4 | ~~托管隐私政策~~ 已完成:privacy/zh/、privacy/en/ 已公示,Play 隐私政策栏已保存(统筹 2026-11-25) | 已完成 |
| G5 | ~~用户协议正文~~ 已完成:terms/zh/、terms/en/ 已公示(主人批准定稿) | 已完成 |
| G6 | 确认 GMA Next-Gen 1.4.0 与披露页"最新版"一致;否则考虑升级插件和 SDK 后复核 | 我 + 统筹 |
| G7 | 前台服务类型申报是否需要,看 Play 管理中心提示 | 统筹 |
| G8 | AdMob 应用关联 Play 商店:上架后关联,关联前投放受限 | 统筹 |
| G9 | 公司英文名、开发者名称一致性;联系地址(可选);政策生效日期 | 统筹 |
| G10 | ~~商店文案写的是"Boss 关"~~ 已改(2026-11-25):完整说明改为"困难关和超难关 / Hard and Super Hard levels",与游戏内标签同名;事实核对改为 21 个超难关、15 个困难关 | 已完成,统筹复核文案即可 |
| G11 | 接入 GameAnalytics 的版本:新增"应用活动、设备 ID、诊断"等的收集,用途为分析;需重写 2.x 节和隐私政策,并等网络放行 | 以后 |
| G12 | Play 数据删除问题、"可选或必需"、临时处理的最终答法 | 统筹 |
| G13 | 最高广告内容分级:建议 T 或更低;在 AdMob 屏蔽控件设置,或写进代码后出新包(二选一) | 统筹核定;写代码则由我 |

## 8. 官方依据
- GMA Next-Gen SDK Play 数据披露:https://developers.google.com/admob/android/next-gen/privacy/play-data-disclosure
- Play 管理中心「数据安全」帮助:https://support.google.com/googleplay/android-developer/answer/10787469
- Android 数据使用申报指南:https://developer.android.com/privacy-and-security/declare-data-use
- 包内核实脚本:/tmp/sweetwin/sp/priv4.ps1–priv10.ps1(清单合并报告、dex 标记、Gradle 缓存)
