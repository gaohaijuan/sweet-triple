package com.candyhouse.bridge;

import android.app.Activity;
import android.os.Bundle;

import androidx.annotation.NonNull;

import com.google.firebase.analytics.FirebaseAnalytics;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;
import org.json.JSONObject;

import java.util.EnumMap;
import java.util.Iterator;
import java.util.Map;

/**
 * Firebase Analytics (GA4) for Candy House, compiled into the game's Gradle
 * build by the build scripts (with google-services.json and the
 * google-services Gradle plugin). Collection is off in the manifest and all
 * four consent types default to denied; scripts/services/analytics.gd turns
 * it on only for a player who is 18 or older and switched statistics on,
 * and off again the moment that stops being true.
 *
 * Only analytics_storage is ever granted; ad_storage, ad_user_data and
 * ad_personalization stay denied (statistics are never used for ads). No
 * user ID is set, the advertising ID is not collected (manifest), and there
 * is no call here that could do either.
 */
public class CandyAnalytics extends GodotPlugin {
	private FirebaseAnalytics analytics;
	private volatile boolean on = false;
	private volatile String instanceId = "";

	public CandyAnalytics(Godot godot) {
		super(godot);
	}

	@NonNull
	@Override
	public String getPluginName() {
		return "CandyAnalytics";
	}

	private FirebaseAnalytics fa() {
		if (analytics == null) {
			Activity activity = getActivity();
			if (activity != null) {
				analytics = FirebaseAnalytics.getInstance(activity.getApplicationContext());
			}
		}
		return analytics;
	}

	private static Map<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus> consent(boolean analyticsGranted) {
		Map<FirebaseAnalytics.ConsentType, FirebaseAnalytics.ConsentStatus> map = new EnumMap<>(FirebaseAnalytics.ConsentType.class);
		map.put(FirebaseAnalytics.ConsentType.ANALYTICS_STORAGE,
				analyticsGranted ? FirebaseAnalytics.ConsentStatus.GRANTED : FirebaseAnalytics.ConsentStatus.DENIED);
		map.put(FirebaseAnalytics.ConsentType.AD_STORAGE, FirebaseAnalytics.ConsentStatus.DENIED);
		map.put(FirebaseAnalytics.ConsentType.AD_USER_DATA, FirebaseAnalytics.ConsentStatus.DENIED);
		map.put(FirebaseAnalytics.ConsentType.AD_PERSONALIZATION, FirebaseAnalytics.ConsentStatus.DENIED);
		return map;
	}

	/** Consent first (analytics only), then collection on; then the app instance ID is read for deletion requests. */
	@UsedByGodot
	public boolean start() {
		FirebaseAnalytics a = fa();
		if (a == null) {
			return false;
		}
		a.setConsent(consent(true));
		a.setAnalyticsCollectionEnabled(true);
		on = true;
		a.getAppInstanceId().addOnCompleteListener(task -> {
			if (task.isSuccessful() && task.getResult() != null) {
				instanceId = task.getResult();
			}
		});
		return true;
	}

	/** Collection off and every consent type denied (persisted by Firebase); nothing is sent from here on. */
	@UsedByGodot
	public boolean stop() {
		on = false;
		FirebaseAnalytics a = fa();
		if (a == null) {
			return false;
		}
		a.setAnalyticsCollectionEnabled(false);
		a.setConsent(consent(false));
		return true;
	}

	/** Params: a JSON object of strings and numbers (booleans as 0/1), already trimmed to GA4's limits by the script. */
	@UsedByGodot
	public boolean logEvent(String name, String paramsJson) {
		FirebaseAnalytics a = fa();
		if (a == null || !on || name == null || name.isEmpty()) {
			return false;
		}
		Bundle b = new Bundle();
		try {
			JSONObject params = new JSONObject(paramsJson == null || paramsJson.isEmpty() ? "{}" : paramsJson);
			Iterator<String> keys = params.keys();
			while (keys.hasNext()) {
				String k = keys.next();
				Object v = params.opt(k);
				if (v instanceof Boolean) {
					b.putLong(k, (Boolean) v ? 1 : 0);
				} else if (v instanceof Integer || v instanceof Long) {
					b.putLong(k, ((Number) v).longValue());
				} else if (v instanceof Number) {
					double d = ((Number) v).doubleValue();
					if (d == Math.rint(d) && Math.abs(d) < 9.0e15) {
						b.putLong(k, (long) d);
					} else {
						b.putDouble(k, d);
					}
				} else if (v instanceof String) {
					b.putString(k, (String) v);
				}
			}
		} catch (Throwable e) {
			return false;
		}
		a.logEvent(name, b);
		return true;
	}

	/** Firebase's app instance ID once collection has started ("" before), for a player's deletion request. */
	@UsedByGodot
	public String appInstanceId() {
		return instanceId;
	}
}
