package com.chengxin.idiom;

import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.Set;

import io.flutter.app.FlutterActivity;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "chengxin/favorites";
    private static final String EXTRA_IDIOM_WORD = "idiom_word";
    private static final String PREFS = "chengxin_idiom";
    private static final String FAVORITES = "favorites";
    private MethodChannel channel;
    private String initialWord;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        initialWord = getIntent().getStringExtra(EXTRA_IDIOM_WORD);

        channel = new MethodChannel(getFlutterView(), CHANNEL);
        channel.setMethodCallHandler(
            (MethodCall call, MethodChannel.Result result) -> {
                SharedPreferences preferences = getSharedPreferences(PREFS, MODE_PRIVATE);
                Set<String> favorites = new LinkedHashSet<>(
                    preferences.getStringSet(FAVORITES, new LinkedHashSet<String>())
                );

                if ("getInitialWord".equals(call.method)) {
                    result.success(initialWord);
                    initialWord = null;
                    return;
                }

                if ("getFavorites".equals(call.method)) {
                    result.success(new ArrayList<>(favorites));
                    return;
                }

                if ("setFavorite".equals(call.method)) {
                    String text = call.argument("text");
                    Boolean favorite = call.argument("favorite");
                    if (text == null || favorite == null) {
                        result.error("bad_args", "Missing text or favorite flag.", null);
                        return;
                    }
                    if (favorite) {
                        favorites.add(text);
                    } else {
                        favorites.remove(text);
                    }
                    preferences.edit().putStringSet(FAVORITES, favorites).apply();
                    result.success(null);
                    return;
                }

                result.notImplemented();
            }
        );
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        String word = intent.getStringExtra(EXTRA_IDIOM_WORD);
        if (word == null || word.length() == 0) {
            return;
        }
        initialWord = word;
        if (channel != null) {
            channel.invokeMethod("openIdiom", word);
        }
    }
}
