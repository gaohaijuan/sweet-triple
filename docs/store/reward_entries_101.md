# 甜蜜三连 1.0.1(44)激励广告入口清单与到达方法

> 依据:正式导出脚本(popups.gd、daily_coin_ads.gd、game_view.gd、shop.gd)和 data/economy.json 的每日上限。
> 每个入口都调用同一个领奖接口:`AdService.show_rewarded(placement)`,每日金币走 `DailyCoinAds` → `show_coin_rewarded`。
> 已买「永久免看广告」的玩家:按钮显示「免费…」,直接发奖,不播广告,日志 `AGE reward placement=… result=free_ad_skip`。

## 入口表
| # | placement | 按钮文字 | 所在弹窗/页面 | 许诺奖励 | 每日上限 |
|---|---|---|---|---|---|
| 1 | checkin_double | 看广告 双倍领取 | 每日签到弹窗(主页「签到」) | 当天签到奖励再给一份(第 1–7 天:50 / 80 / 100 金币、洗牌 1、150 / 200 / 300 金币 + 撤回 / 移出 / 洗牌各 1) | 1 |
| 2 | win_double | 看广告 双倍金币 | 过关胜利弹窗 | 本关金币 ×2 | 99 |
| 3 | revive | 看广告复活 | 失败弹窗(槽满等) | 复活,继续本关 | 99 |
| 4 | life | 看广告 +1 体力 | 体力弹窗(主页爱心「+」,或体力为 0 时开始第 6 关及以后) | 体力 +1 | 5 |
| 5 | booster(撤回) | 看广告 免费获得 | 关卡内点「撤回」且数量为 0 时的「道具不足」弹窗 | 撤回 +1 | 3(三种道具合计) |
| 6 | booster(移出) | 同上 | 关卡内「移出」数量为 0 | 移出 +1 | 同上 |
| 7 | booster(洗牌) | 同上 | 关卡内「洗牌」数量为 0 | 洗牌 +1 | 同上 |
| 8 | chest_double(星星宝箱) | 看广告 双倍领取 | 主页「宝箱」集满 30 星开启后的「恭喜获得」 | 宝箱奖励(40 金币 + 随机道具 1)再给一份 | 99(chest_double 合计) |
| 9 | chest_double(三星宝箱) | 同上 | 地图上三星关卡的「三星宝箱」→「恭喜获得」 | 该宝箱奖励再给一份 | 同上 |
| 10 | chest_double(章节宝箱) | 同上 | 打完第 10、20…关后的「章节宝箱」 | 60 金币 + 移出 1 + 洗牌 1 再给一份 | 同上 |
| 11 | chest_double(装修完成) | 同上 | 糖果屋一间房摆满后的「装修完成!」 | 该房间奖励再给一份 | 同上 |
| 12 | daily_coins | 每日广告金币卡上的绿色按钮 | 商店 › 金币页的「每日广告金币」卡 | 100 金币 | 3 |

注:签到、宝箱、装修三处弹窗里另有不看广告的「领取」按钮,只领一份,不是广告入口。设置里的「预览付费商品」只在预览里模拟,也不是真实广告入口。

## 共同行为(所有入口)
- 只有看完广告(`earned`)之后再关闭,才发奖、记一次次数、存档。日志依次是 `ADS shown` → `ADS reward_earned` → `ADS closed result=earned` → `AGE reward placement=… earned=true`。
- 中途关闭(`result=cancelled`)或展示失败(`result=failed`):不发奖、不扣次数,按钮恢复可点,可以重试。
- 每次看广告的回调都带序号,前一条广告迟到的回调不会结算下一条。
- 广告没加载好:提示「广告加载失败,请稍后再试」,游戏照常进行。
- 次数用完:按钮变灰。
- 青少年(英国两档,规则表 data/teen_rules.json):请求是 CHILD + G。缺同意、缺 TCF 第 1 项、地区失效、切回前台时不再合格:按钮不显示或不可点,已缓存的广告丢弃。
- 12 岁及以下、暂不回答、未答:所有广告入口都不显示,没有任何请求。

## QA 进度准备(只在 QA 包生效,写进 files/qa_ump.json 的 "prep",下次冷启动生效一次)
通用写法(把 PREP 换成下面各入口的值;region、geography、age_reset 按要测的年龄档和地区搭配):
```
adb shell am force-stop com.candyhouse.game.qa
'{"age_reset":true,"region":"gb","geography":"eea","prep":PREP}' | adb shell "run-as com.candyhouse.game.qa sh -c 'cat > files/qa_ump.json'"
```
| # | PREP | 到达步骤 |
|---|---|---|
| 1 | `{"tutorial_done":true,"checkin_reset":true,"ads_reset":true}` | 主页 › 签到 › 领取当天奖励后点「看广告 双倍领取」 |
| 2 | `{"tutorial_done":true,"unlocked":3,"ads_reset":true}` | 打第 1–3 关任一关并过关 › 胜利弹窗 |
| 3 | `{"tutorial_done":true,"unlocked":7,"ads_reset":true}` | 进第 7 关,连续点 7 个不同的甜点把槽填满 › 失败弹窗 |
| 4 | `{"tutorial_done":true,"unlocked":7,"lives":0,"ads_reset":true}` | 主页点爱心「+」,或开始第 7 关 › 体力弹窗 |
| 5–7 | `{"tutorial_done":true,"unlocked":7,"boosters":{"undo":0,"move_out":0,"shuffle":0},"ads_reset":true}` | 进第 7 关 › 依次点撤回 / 移出 / 洗牌 › 道具不足弹窗(三种合计 3 次) |
| 8 | `{"tutorial_done":true,"stars":{"1":3,"2":3,"3":3,"4":3,"5":3,"6":3,"7":3,"8":3,"9":3,"10":3},"unlocked":11,"ads_reset":true}` | 主页「宝箱 30/30」› 开启 › 恭喜获得 |
| 9 | `{"tutorial_done":true,"stars":{"5":3},"unlocked":6,"ads_reset":true}` | 地图 › 第 5 关旁的三星宝箱 › 恭喜获得 |
| 10 | `{"tutorial_done":true,"unlocked":10,"ads_reset":true}` | 打完第 10 关 › 胜利弹窗关闭后出现章节宝箱 |
| 11 | `{"tutorial_done":true,"coins":99999,"ads_reset":true}` | 糖果屋 › 第一间房的空位依次购买并摆放到全满 › 装修完成! |
| 12 | `{"tutorial_done":true,"ads_reset":true}` | 商店 › 金币页 ›「每日广告金币」卡的绿色按钮 |

年龄与地区搭配:
- 青少年英国:`"region":"gb"` + 年龄题选 13–15 或 16–17(配 age_reset)。
- 成人:选 18+(不要 region,也可以)。
- 受限:`"region":"dk"` + 13–15,或 `"region":"unknown"` / `"conflict"` / `"multi_sim"`。这几种应看不到任何广告入口。
- UMP 拒绝或撤回:同意表单点拒绝,或在设置 › 隐私选项里撤回。

## 观测方式(QA 包,`adb logcat -s godot:I`,不含任何 ID)
- 年龄与地区:`AGE eligibility band=… country=… why=… mode=adult|teen|none [QA_SIMULATED_REGION]`
- 同意:`UMP <step> consentStatus=… privacyOptions=… canRequestAds=… gdpr=… purpose1=… teen=…`
- 广告配置:
  - `ADS launch init_provider_present=false`:启动时 MobileAdsInitProvider 不在。
  - `ADS config_set …`:SDK 启动前设置。
  - `ADS sdk_ready readback …`、`ADS readback before_load …`、`ADS request_config_at_load …`:三次读回。
- 结果:
  - `ADS shown` / `ADS reward_earned` / `ADS closed result=earned|cancelled|failed`
  - `AGE reward placement=<入口> mode=<adult|teen> earned=<true|false>`(每日金币:`AGE reward placement=daily_coins result=…`)
- Google Ad Inspector:设置 › UMP 调试(QA)› Ad Inspector。
