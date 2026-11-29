package com.candyhouse.bridge;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;

import androidx.annotation.NonNull;

import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.AgeRestrictedTreatment;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.RequestConfiguration;
import com.google.android.gms.ads.ResponseInfo;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;
import com.google.android.ump.ConsentDebugSettings;
import com.google.android.ump.ConsentForm;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;
import com.unity3d.ads.metadata.MetaData;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.HashSet;
import java.util.Set;

/**
 * Google Mobile Ads for Candy House through play-services-ads (on Google
 * Play's Families Self-Certified Ads SDK list) and the User Messaging
 * Platform, compiled into the game's Gradle build (copied in by the build
 * scripts) in place of the earlier plugin. Only what the game uses: the
 * consent request, its form and the privacy options, starting the SDK with
 * the request configuration (age treatment, content cap) set before
 * anything loads, and one rewarded ad at a time. Results come back as
 * signals; every call is made on the UI thread where Google asks for it.
 */
public class CandyAds extends GodotPlugin {
	private ConsentForm form;
	private volatile RewardedAd rewarded;
	private int shows;

	public CandyAds(Godot godot) {
		super(godot);
	}

	@NonNull
	@Override
	public String getPluginName() {
		return "CandyAds";
	}

	@NonNull
	@Override
	public Set<SignalInfo> getPluginSignals() {
		Set<SignalInfo> signals = new HashSet<>();
		for (String name : new String[] {"ump_updated", "ump_form_loaded", "ump_form_closed", "privacy_form_closed",
				"ads_ready", "rewarded_loaded", "rewarded_failed", "rewarded_event"}) {
			signals.add(new SignalInfo(name, String.class));
		}
		return signals;
	}

	private ConsentInformation consent(Context context) {
		return UserMessagingPlatform.getConsentInformation(context);
	}

	private boolean onUi(Runnable step, String signal) {
		return onUi(step, signal, "failed ");
	}

	/**
	 * Runs `step` on the UI thread; when it cannot run (no activity) or throws,
	 * `signal` reports `failPrefix` + the reason, so a rewarded showing's
	 * failure carries its number ("<number> show_failed ...") like its other
	 * events and the game never waits for an ad that will not come.
	 */
	private boolean onUi(Runnable step, String signal, String failPrefix) {
		Activity activity = getActivity();
		if (activity == null) {
			emitSignal(signal, failPrefix + "no_activity");
			return false;
		}
		activity.runOnUiThread(() -> {
			try {
				step.run();
			} catch (Throwable e) {
				emitSignal(signal, failPrefix + e.getClass().getSimpleName());
			}
		});
		return true;
	}

	// ------------------------------------------------------------ consent (UMP)

	/** Asks UMP for this start's consent status; QA builds pass a debug region. */
	@UsedByGodot
	public void umpUpdate(final boolean underAgeOfConsent, final int debugGeography, final String testDeviceHash) {
		onUi(() -> {
			Activity activity = getActivity();
			ConsentRequestParameters.Builder builder = new ConsentRequestParameters.Builder().setTagForUnderAgeOfConsent(underAgeOfConsent);
			if (debugGeography != 0) {
				builder.setConsentDebugSettings(new ConsentDebugSettings.Builder(activity).setDebugGeography(debugGeography)
						.addTestDeviceHashedId(testDeviceHash).build());
			}
			consent(activity).requestConsentInfoUpdate(activity, builder.build(),
					() -> emitSignal("ump_updated", "ok"),
					error -> emitSignal("ump_updated", "failed " + error.getErrorCode()));
		}, "ump_updated");
	}

	/**
	 * {"consent":n,"privacy":n,"can_request":b,"form":b,"gdpr":n,"purpose1":"1"|"0"|""}:
	 * UMP's statuses and, from the TCF strings it stores, whether GDPR applies
	 * here and whether purpose 1 (store or access information on a device)
	 * was consented to.
	 */
	@UsedByGodot
	public String umpStatus() {
		Activity activity = getActivity();
		if (activity == null) {
			return "{}";
		}
		try {
			Context context = activity.getApplicationContext();
			ConsentInformation info = consent(context);
			SharedPreferences tcf = context.getSharedPreferences(context.getPackageName() + "_preferences", Context.MODE_PRIVATE);
			Object gdpr = tcf.getAll().get("IABTCF_gdprApplies");
			String purposes = tcf.getString("IABTCF_PurposeConsents", "");
			return "{\"consent\":" + info.getConsentStatus() + ",\"privacy\":" + info.getPrivacyOptionsRequirementStatus().ordinal()
					+ ",\"can_request\":" + info.canRequestAds() + ",\"form\":" + info.isConsentFormAvailable()
					+ ",\"gdpr\":" + (gdpr instanceof Integer ? gdpr : -1)
					+ ",\"purpose1\":\"" + (purposes != null && !purposes.isEmpty() ? purposes.substring(0, 1) : "") + "\"}";
		} catch (Throwable e) {
			return "{\"error\":\"" + e.getClass().getSimpleName() + "\"}";
		}
	}

	@UsedByGodot
	public void umpLoadForm() {
		onUi(() -> UserMessagingPlatform.loadConsentForm(getActivity(),
				loaded -> {
					form = loaded;
					emitSignal("ump_form_loaded", "ok");
				},
				error -> emitSignal("ump_form_loaded", "failed " + error.getErrorCode())), "ump_form_loaded");
	}

	@UsedByGodot
	public void umpShowForm() {
		onUi(() -> {
			ConsentForm shown = form;
			form = null;
			if (shown == null) {
				emitSignal("ump_form_closed", "failed no_form");
				return;
			}
			shown.show(getActivity(), error -> emitSignal("ump_form_closed", error == null ? "" : "failed " + error.getErrorCode()));
		}, "ump_form_closed");
	}

	@UsedByGodot
	public void umpShowPrivacyOptions() {
		onUi(() -> UserMessagingPlatform.showPrivacyOptionsForm(getActivity(),
				error -> emitSignal("privacy_form_closed", error == null ? "" : "failed " + error.getErrorCode())), "privacy_form_closed");
	}

	@UsedByGodot
	public void umpReset() {
		Activity activity = getActivity();
		if (activity != null) {
			consent(activity).reset();
		}
	}

	// ------------------------------------------------------------ ads

	private static RequestConfiguration configuration(String treatment, String maxRating) {
		RequestConfiguration.Builder builder = new RequestConfiguration.Builder();
		if ("child".equals(treatment)) {
			builder.setAgeRestrictedTreatment(AgeRestrictedTreatment.CHILD);
		} else if ("teen".equals(treatment)) {
			builder.setAgeRestrictedTreatment(AgeRestrictedTreatment.TEEN);
		}
		if ("G".equals(maxRating)) {
			builder.setMaxAdContentRating(RequestConfiguration.MAX_AD_CONTENT_RATING_G);
		} else if ("PG".equals(maxRating)) {
			builder.setMaxAdContentRating(RequestConfiguration.MAX_AD_CONTENT_RATING_PG);
		} else if ("T".equals(maxRating)) {
			builder.setMaxAdContentRating(RequestConfiguration.MAX_AD_CONTENT_RATING_T);
		}
		return builder.build();
	}

	private static String describe(RequestConfiguration rc) {
		if (rc == null) {
			return "none";
		}
		String rating = rc.getMaxAdContentRating();
		return "treatment=" + rc.getAgeRestrictedTreatment() + " rating=" + (rating == null || rating.isEmpty() ? "unset" : rating)
				+ " tfcd=" + rc.getTagForChildDirectedTreatment() + " tfua=" + rc.getTagForUnderAgeOfConsent();
	}

	/**
	 * Sets the request configuration (every request inherits it), then starts
	 * the SDK on a background thread; ads_ready carries the configuration read
	 * back once it is done. Nothing is loaded here.
	 */
	@UsedByGodot
	public String adsInitialize(String treatment, String maxRating) {
		final Activity activity = getActivity();
		if (activity == null) {
			return "error no_activity";
		}
		RequestConfiguration rc = configuration(treatment, maxRating);
		MobileAds.setRequestConfiguration(rc);
		final Context context = activity.getApplicationContext();
		final String unityUs = unityUsPrivacy(context);
		new Thread(() -> {
			try {
				MobileAds.initialize(context, status -> emitSignal("ads_ready", describe(MobileAds.getRequestConfiguration())));
			} catch (Throwable e) {
				emitSignal("ads_ready", "error " + e.getClass().getSimpleName());
			}
		}).start();
		return "set " + describe(rc) + " unity_us=" + unityUs;
	}

	/**
	 * US state privacy for Unity Ads, which bids for adult requests through
	 * AdMob mediation: Google's UMP keeps the US choice in the IAB GPP strings,
	 * and the Unity adapter does not read them. When a US section (GPP SID 7
	 * and up) applies on this device, Unity is told not to use personal
	 * information (privacy.consent=false), so it serves contextual ads only.
	 * Elsewhere nothing is set (GDPR consent reaches Unity through the TCF
	 * strings, which the adapter forwards itself).
	 */
	private static String unityUsPrivacy(Context context) {
		try {
			SharedPreferences prefs = context.getSharedPreferences(context.getPackageName() + "_preferences", Context.MODE_PRIVATE);
			Object sid = prefs.getAll().get("IABGPP_GppSID");
			boolean us = false;
			if (sid != null) {
				for (String part : String.valueOf(sid).split("[_,\\s]+")) {
					try {
						if (Integer.parseInt(part.trim()) >= 7) {
							us = true;
						}
					} catch (NumberFormatException ignored) {
						// not a section id
					}
				}
			}
			if (!us) {
				return "not_set";
			}
			MetaData meta = new MetaData(context);
			meta.set("privacy.consent", false);
			meta.commit();
			return "no_personal";
		} catch (Throwable e) {
			return "error_" + e.getClass().getSimpleName();
		}
	}

	/** The configuration every ad request inherits now, read back. */
	@UsedByGodot
	public String adsConfiguration() {
		try {
			return describe(MobileAds.getRequestConfiguration());
		} catch (Throwable e) {
			return "error " + e.getClass().getSimpleName();
		}
	}

	@UsedByGodot
	public void rewardedLoad(final String adUnit) {
		onUi(() -> RewardedAd.load(getActivity(), adUnit, new AdRequest.Builder().build(), new RewardedAdLoadCallback() {
			@Override
			public void onAdLoaded(@NonNull RewardedAd ad) {
				rewarded = ad;
				emitSignal("rewarded_loaded", describe(MobileAds.getRequestConfiguration()) + " adapter=" + adapterOf(ad.getResponseInfo()));
			}

			@Override
			public void onAdFailedToLoad(@NonNull LoadAdError error) {
				emitSignal("rewarded_failed", String.valueOf(error.getCode()));
			}
		}), "rewarded_failed");
	}

	/** Which ad source filled the request (AdMob or a mediated network such as Unity Ads). */
	private static String adapterOf(ResponseInfo info) {
		try {
			String name = info == null ? null : info.getMediationAdapterClassName();
			return name == null || name.isEmpty() ? "unknown" : name;
		} catch (Throwable e) {
			return "unknown";
		}
	}

	@UsedByGodot
	public boolean rewardedReady() {
		return rewarded != null;
	}

	/** Drops a loaded ad that may no longer be shown. */
	@UsedByGodot
	public void rewardedDiscard() {
		rewarded = null;
	}

	/**
	 * Shows the loaded ad and returns this showing's number; rewarded_event
	 * reports "<number> shown", "<number> earned" (the reward was earned),
	 * "<number> closed" (dismissed) or "<number> show_failed <code|reason>",
	 * every one of them numbered (also when there is no activity or the show
	 * throws), so a late event from an earlier ad never settles a later one.
	 * Some ad sources report "earned" just after "closed"; the game allows for it.
	 */
	@UsedByGodot
	public int rewardedShow() {
		final int number = ++shows;
		final String tag = number + " ";
		onUi(() -> {
			RewardedAd ad = rewarded;
			rewarded = null;
			if (ad == null) {
				emitSignal("rewarded_event", tag + "show_failed none");
				return;
			}
			ad.setFullScreenContentCallback(new FullScreenContentCallback() {
				@Override
				public void onAdShowedFullScreenContent() {
					emitSignal("rewarded_event", tag + "shown");
				}

				@Override
				public void onAdDismissedFullScreenContent() {
					emitSignal("rewarded_event", tag + "closed");
				}

				@Override
				public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
					emitSignal("rewarded_event", tag + "show_failed " + error.getCode());
				}
			});
			ad.show(getActivity(), item -> emitSignal("rewarded_event", tag + "earned"));
		}, "rewarded_event", tag + "show_failed ");
		return number;
	}

	/**
	 * Whether play-services-ads' MobileAdsInitProvider is in this build: the
	 * build removes it (tools:node="remove") so nothing of the ads SDK runs at
	 * launch, before the age answer.
	 */
	@UsedByGodot
	public boolean initProviderPresent() {
		Activity activity = getActivity();
		if (activity == null) {
			return false;
		}
		try {
			activity.getPackageManager().getProviderInfo(new ComponentName(activity, "com.google.android.gms.ads.MobileAdsInitProvider"), 0);
			return true;
		} catch (Throwable e) {
			return false;
		}
	}

	/** QA builds: Google's Ad Inspector (requests, age signals, mediation). */
	@UsedByGodot
	public void openAdInspector() {
		Activity activity = getActivity();
		if (activity != null) {
			activity.runOnUiThread(() -> MobileAds.openAdInspector(activity, error -> { }));
		}
	}
}
