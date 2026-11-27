# Candy House (甜蜜三连) for Android — Privacy Policy (DRAFT)

> Draft, not published. Matches build 0.7.3 (versionCode 27, package com.candyhouse.game).
> Items marked [TO VERIFY] must be confirmed or completed before publication; remove this box and all markers then.
> Effective date: [TBD] · Version: Draft 2 (2026-11-25)

## Who we are

Candy House ("the game") is developed and operated by Zhengzhou Tengda Game Technology Co., Ltd. (郑州腾达游戏科技有限公司, "we", "us"). [TO VERIFY: English company name, and that it matches the Google Play developer account]

Email: tengdagames@gmail.com
Website: https://www.tengdagames.com
Postal address: [TO ADD, optional]

This policy applies only to the Android version of the game distributed on Google Play. It does not apply to our website or to other games.

## Summary

- The game has **no user accounts**, and we run **no servers of our own**. We do not receive your game data.
- Your progress, coins and settings are stored only on your device.
- The game offers optional rewarded video ads through **Google AdMob**. Google's SDK communicates directly with Google and collects certain device and usage data (see section 2).
- In-app purchases are processed by **Google Play**. We never see your card or other payment details.
- This version contains **no analytics SDK**.

## 1. Information stored on your device

To make the game work, it keeps the following in the app's private storage on your device. **None of it is sent to us.**

- Level progress and stars, coins, boosters, lives and their refill time.
- Daily check-in progress, chest and pack claims, and the state of limited-time offers.
- Your decorated house and furniture.
- Settings: music, sound effects, vibration and language.
- Whether you have accepted this policy.
- How many rewarded ads you watched today, to apply the daily limits.
- Purchase records: the products you own, plus a **one-way hash** (SHA-256) of each purchase token, so the same order is never delivered twice. We do not store the token itself or any payment details.

Uninstalling the game, or clearing its storage in Android settings, deletes all of this permanently. Permanent purchases can be recovered with "Restore purchases".

## 2. Advertising (Google AdMob)

The game shows **rewarded video ads only**, and only when you tap a "watch ad" button. There are no interstitial or banner ads. Players who bought "Permanent Ad Skip" receive those rewards without watching a video (daily limits still apply).

Ads are provided by Google through the Google Mobile Ads SDK (GMA Next-Gen SDK) and Google's User Messaging Platform (UMP) SDK. According to Google's published data disclosure, the ads SDK automatically collects the following and shares it with Google for **advertising and ad measurement, analytics, and fraud prevention and security**:

- **Approximate location**: your device's IP address, which may be used to estimate its general location. The game does not request location permission.
- **App interactions**: ad-related interactions such as app launches, taps and video views.
- **Diagnostics**: app and SDK performance, such as launch time, hang rate and energy use.
- **Device identifiers**: the Android advertising ID and the app set ID. [TO VERIFY: whether Google's "other identifiers related to signed-in accounts on the device, if applicable" applies]

This data is encrypted in transit using TLS. Google collects and processes it directly; we cannot view or delete it. To learn how Google uses this data, see:

- Google Privacy Policy: https://policies.google.com/privacy
- How Google uses information from sites or apps that use its services: https://policies.google.com/technologies/partner-sites

[TO VERIFY: this disclosure follows Google's page for the latest GMA Next-Gen SDK; the build ships ads-mobile-sdk 1.4.0, so confirm the two match.]

**Your choices:**

- **Consent.** In the EEA, the UK, Switzerland and other places where the law requires consent, the game asks for your consent before it first requests an ad. It uses Google's consent form to ask about personalized ads and related processing. [TO VERIFY: the form appears only after a GDPR message is published in AdMob "Privacy & messaging"]
- **US states.** Where applicable, you can opt out of personalized ads ("Do not sell or share my personal information") through Google's message. [TO VERIFY: a US state regulations message must be published in AdMob]
- **Change your choice.** In those regions, the game's Settings show "Privacy options", where you can change your choice at any time.
- **Advertising ID.** You can reset or delete your advertising ID, or opt out of ad personalization, in Android settings.
- **No ads needed.** Every ad is optional, and the game is fully playable without watching any.

## 3. In-app purchases (Google Play)

Purchases go through Google Play's billing system. Google collects and processes your payment method and card details; we cannot access them.

When you buy something, Google Play returns the order details to the game on your device: product ID, purchase token and signature. The game checks the signature on the device and delivers the item. It keeps only a one-way hash of the token, so the order is never delivered twice (see section 1). **This information is not sent to us.**

For Google Play's practices, see the Google Privacy Policy above.

## 4. Permissions

| Permission | Why | Declared by |
|---|---|---|
| Internet, network state | Load ads; connect to Google Play billing | Ads plugin |
| Advertising ID (AD_ID) | Lets the ads SDK read the advertising ID for ad delivery and measurement | Ads plugin / Google ads SDK |
| Read basic phone state (READ_BASIC_PHONE_STATE) | Declared by Google's ads SDK. It cannot read your phone number or calls, and the game's own code does not use it | Google ads SDK |
| Google Play billing (BILLING) | In-app purchases | Play Billing Library |
| Vibrate | Haptic feedback; can be turned off in Settings | Game engine |
| Wake lock, foreground service | Declared by Android's background-work library, which the SDKs depend on. The game itself does not start foreground services | androidx WorkManager |

The game does **not** request location, camera, microphone, contacts, SMS, call log or storage permissions.

## 5. Sharing and sale of information

Apart from emails you choose to send us, we do not collect, sell or share your personal information ourselves. The data described in sections 2 and 3 is exchanged directly between Google's SDKs and Google, under Google's policies.

**When you contact us.** If you tap "Send email" in the game's Settings › Contact Us, or email us directly, your mail app sends the message and we receive your email address and whatever you write. We use it only to answer and resolve your request. We do not use it for advertising, sell it or share it with third parties. We delete these emails once the matter is resolved, and you can ask us to delete them at any time. [TO VERIFY: email retention period]

## 6. Retention and deletion

- **On your device:** kept until you uninstall the game or clear its data.
- **Held by us:** none, apart from support emails you send us. We have no servers and keep no copy of your game data, so there is nothing on our side to delete. Support emails are handled as described in section 5.
- **Collected by Google:** handled under Google's retention policy (https://policies.google.com/technologies/retention). You can reset or delete your advertising ID in Android settings.

For questions, or for help with deletion, email tengdagames@gmail.com. [TO VERIFY: response time]

## 7. Children

The game is intended for players aged 13 and over and is not directed to children under 13. We do not knowingly collect personal information from children. If you are a parent or guardian and believe your child has used the game and provided personal information, please contact us.

If you are under 18 (or the age of majority where you live), please make in-app purchases only with the knowledge and consent of a parent or guardian. Requirements for minors' data and ad consent differ by region; the game handles them through Google's consent messages described in section 2.

## 8. International transfers

Google processes advertising and billing data on its servers worldwide. This data may be transferred outside your country or region.

## 9. Your rights

Depending on where you live (for example under the EU GDPR, the UK GDPR, or the California CCPA/CPRA), you may have rights to access, correct, delete, restrict or object to the processing of personal information. Apart from support emails you send us, we do not hold your personal information. For advertising-related data, use the controls in section 2 or Google's tools. For anything else, please contact us.

## 10. Security

Data sent between the ads SDK and Google is encrypted with TLS. Game data is kept in Android's app-private storage, which other apps cannot read directly.

## 11. Changes to this policy

When this policy changes, we will update the effective date and version at the top of this page. If a future version of the game adds new data processing, such as analytics, we will update this policy before that release and notify you in the game.

## 12. Contact us

Zhengzhou Tengda Game Technology Co., Ltd.
Email: tengdagames@gmail.com (in the game: Settings › Contact Us)
Website: https://www.tengdagames.com
