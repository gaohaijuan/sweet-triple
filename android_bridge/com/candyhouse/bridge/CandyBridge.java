package com.candyhouse.bridge;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.telephony.TelephonyManager;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.Locale;
import java.util.Map;

/**
 * Candy House's own Android bridge, compiled into the game's Gradle build
 * (copied in by the build scripts; no outside service, no new permission):
 * - the SIM and network countries for the age and region rules, read on the
 *   device and never stored or sent;
 * - the GameAnalytics install ID kept in that SDK's own preferences, read
 *   without starting it (for a player's request to delete their data), and
 *   turning off its advertising-ID tracking before it starts.
 */
public class CandyBridge extends GodotPlugin {
	private static final String GA_PREFERENCES = "GameAnalytics";

	public CandyBridge(Godot godot) {
		super(godot);
	}

	@NonNull
	@Override
	public String getPluginName() {
		return "CandyBridge";
	}

	private Context context() {
		Activity activity = getActivity();
		return activity != null ? activity.getApplicationContext() : null;
	}

	/** {"sim":"gb","network":"gb","sims":1,"slots":2,"roaming":false}; "" = unknown. */
	@UsedByGodot
	public String regionSignals() {
		Context context = context();
		if (context == null) {
			return "{\"error\":\"no_context\"}";
		}
		try {
			TelephonyManager tm = (TelephonyManager) context.getSystemService(Context.TELEPHONY_SERVICE);
			if (tm == null) {
				return "{\"error\":\"no_telephony\"}";
			}
			int slots = Build.VERSION.SDK_INT >= 30 ? tm.getActiveModemCount() : tm.getPhoneCount();
			int ready = 0;
			if (Build.VERSION.SDK_INT >= 26) {
				for (int i = 0; i < slots; i++) {
					if (tm.getSimState(i) == TelephonyManager.SIM_STATE_READY) {
						ready++;
					}
				}
			} else if (tm.getSimState() == TelephonyManager.SIM_STATE_READY) {
				ready = 1;
			}
			return "{\"sim\":\"" + iso(tm.getSimCountryIso()) + "\",\"network\":\"" + iso(tm.getNetworkCountryIso())
					+ "\",\"sims\":" + ready + ",\"slots\":" + slots + ",\"roaming\":" + tm.isNetworkRoaming() + "}";
		} catch (Throwable e) {
			return "{\"error\":\"" + e.getClass().getSimpleName() + "\"}";
		}
	}

	private static String iso(String code) {
		return code == null ? "" : code.toLowerCase(Locale.ROOT).replaceAll("[^a-z]", "");
	}

	/** GameAnalytics stops reading the advertising ID (call before it starts). */
	@UsedByGodot
	public boolean gameAnalyticsNoAdId() {
		try {
			Class.forName("com.gameanalytics.sdk.GameAnalytics").getMethod("setGAIDTracking", boolean.class).invoke(null, false);
			return true;
		} catch (Throwable e) {
			return false;
		}
	}

	/**
	 * The install ID GameAnalytics stored when it last ran here, without
	 * starting it: {"random":"...","last":"...","type":"..."}; empty values
	 * when it never ran (nothing is created).
	 */
	@UsedByGodot
	public String gameAnalyticsStoredId() {
		Context context = context();
		if (context == null) {
			return "{}";
		}
		try {
			SharedPreferences preferences = context.getSharedPreferences(GA_PREFERENCES, Context.MODE_PRIVATE);
			Map<String, ?> all = preferences.getAll();
			return "{\"random\":" + quote(all.get("ga_random_user_id")) + ",\"last\":" + quote(all.get("ga_last_used_identifier"))
					+ ",\"type\":" + quote(all.get("ga_user_id_type")) + "}";
		} catch (Throwable e) {
			return "{}";
		}
	}

	private static String quote(Object value) {
		String s = value == null ? "" : value.toString();
		return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
	}
}
