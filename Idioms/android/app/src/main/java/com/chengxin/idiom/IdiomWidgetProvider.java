package com.chengxin.idiom;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.SystemClock;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

public abstract class IdiomWidgetProvider extends AppWidgetProvider {
    private static final String ACTION_REFRESH = "com.chengxin.idiom.ACTION_REFRESH_WIDGET";
    private static final String EXTRA_IDIOM_WORD = "idiom_word";
    private static final long REFRESH_INTERVAL_MS = 10 * 60 * 1000L;
    private static List<WidgetIdiom> cachedIdioms;

    protected abstract int layoutRes();

    protected abstract boolean showDetail();

    protected abstract int requestCode();

    @Override
    public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (!ACTION_REFRESH.equals(intent.getAction())) {
            return;
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, getClass()));
        onUpdate(context, manager, ids);
        scheduleRefresh(context);
    }

    @Override
    public void onUpdate(Context context, AppWidgetManager appWidgetManager, int[] appWidgetIds) {
        for (int appWidgetId : appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId);
        }
        scheduleRefresh(context);
    }

    @Override
    public void onEnabled(Context context) {
        super.onEnabled(context);
        scheduleRefresh(context);
    }

    @Override
    public void onDisabled(Context context) {
        super.onDisabled(context);
        AlarmManager alarmManager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (alarmManager != null) {
            alarmManager.cancel(refreshPendingIntent(context));
        }
    }

    private void updateWidget(Context context, AppWidgetManager appWidgetManager, int appWidgetId) {
        WidgetIdiom idiom = pickIdiom(context);
        RemoteViews views = new RemoteViews(context.getPackageName(), layoutRes());
        views.setTextViewText(R.id.widget_pinyin, idiom.pinyin);
        views.setTextViewText(R.id.widget_idiom, idiom.text);

        if (showDetail()) {
            views.setTextViewText(R.id.widget_meaning, oneLine(idiom.meaning));
        }

        Intent intent = new Intent(context, MainActivity.class);
        intent.putExtra(EXTRA_IDIOM_WORD, idiom.text);
        PendingIntent pendingIntent = PendingIntent.getActivity(
            context,
            appWidgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT
        );
        views.setOnClickPendingIntent(R.id.widget_idiom, pendingIntent);
        views.setOnClickPendingIntent(R.id.widget_root, pendingIntent);

        appWidgetManager.updateAppWidget(appWidgetId, views);
    }

    private WidgetIdiom pickIdiom(Context context) {
        List<WidgetIdiom> idioms = loadIdioms(context);
        long slot = System.currentTimeMillis() / REFRESH_INTERVAL_MS;
        int index = Math.abs((int) ((slot * 1103515245L + requestCode() * 2654435761L) % idioms.size()));
        return idioms.get(index);
    }

    private void scheduleRefresh(Context context) {
        AlarmManager alarmManager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (alarmManager == null) {
            return;
        }
        long next = SystemClock.elapsedRealtime() + REFRESH_INTERVAL_MS;
        alarmManager.setInexactRepeating(
            AlarmManager.ELAPSED_REALTIME,
            next,
            REFRESH_INTERVAL_MS,
            refreshPendingIntent(context)
        );
    }

    private PendingIntent refreshPendingIntent(Context context) {
        Intent intent = new Intent(context, getClass());
        intent.setAction(ACTION_REFRESH);
        return PendingIntent.getBroadcast(context, requestCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private List<WidgetIdiom> loadIdioms(Context context) {
        if (cachedIdioms != null && !cachedIdioms.isEmpty()) {
            return cachedIdioms;
        }
        List<WidgetIdiom> parsed = new ArrayList<>();
        try {
            InputStream input = context.getAssets().open("idioms.json");
            String json = readFully(input);
            JSONArray rows = new JSONArray(json);
            for (int i = 0; i < rows.length(); i++) {
                JSONObject row = rows.getJSONObject(i);
                String word = row.optString("word", "").trim();
                if (word.length() == 0) {
                    continue;
                }
                parsed.add(new WidgetIdiom(
                    word,
                    row.optString("pinyin", "").trim(),
                    clean(row.optString("explanation", "")),
                    clean(row.optString("example", ""))
                ));
            }
        } catch (Exception ignored) {
            parsed.clear();
        }
        if (parsed.isEmpty()) {
            parsed.add(new WidgetIdiom("\u89c1\u8d24\u601d\u9f50", "jian xian si qi", "\u89c1\u5230\u5fb7\u624d\u517c\u5907\u7684\u4eba\uff0c\u5c31\u60f3\u7740\u5411\u4ed6\u770b\u9f50\u3002", "\u89c1\u8d24\u601d\u9f50\uff0c\u662f\u4e00\u79cd\u5411\u699c\u6837\u9760\u8fd1\u7684\u81ea\u89c9\u3002"));
        }
        cachedIdioms = diversify(parsed);
        return cachedIdioms;
    }

    private List<WidgetIdiom> diversify(List<WidgetIdiom> source) {
        Collections.shuffle(source, new Random(System.currentTimeMillis()));
        Map<String, List<WidgetIdiom>> buckets = new LinkedHashMap<>();
        for (WidgetIdiom idiom : source) {
            String head = idiom.text.length() == 0 ? "" : idiom.text.substring(0, 1);
            if (!buckets.containsKey(head)) {
                buckets.put(head, new ArrayList<WidgetIdiom>());
            }
            buckets.get(head).add(idiom);
        }

        List<String> heads = new ArrayList<>(buckets.keySet());
        Collections.sort(heads, (a, b) -> buckets.get(b).size() - buckets.get(a).size());
        List<WidgetIdiom> result = new ArrayList<>();
        String lastHead = "";
        while (result.size() < source.size()) {
            String chosen = null;
            for (String head : heads) {
                List<WidgetIdiom> bucket = buckets.get(head);
                if (bucket != null && !bucket.isEmpty() && !head.equals(lastHead)) {
                    chosen = head;
                    break;
                }
            }
            if (chosen == null) {
                for (String head : heads) {
                    List<WidgetIdiom> bucket = buckets.get(head);
                    if (bucket != null && !bucket.isEmpty()) {
                        chosen = head;
                        break;
                    }
                }
            }
            List<WidgetIdiom> bucket = buckets.get(chosen);
            result.add(bucket.remove(bucket.size() - 1));
            lastHead = chosen;
        }
        return result;
    }

    private String readFully(InputStream input) throws Exception {
        try {
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int count;
            while ((count = input.read(buffer)) != -1) {
                output.write(buffer, 0, count);
            }
            return output.toString("UTF-8");
        } finally {
            input.close();
        }
    }

    private static String clean(String value) {
        if (value == null) {
            return "";
        }
        String text = value.trim();
        if ("\u65e0".equals(text) || "\u6682\u65e0".equals(text)) {
            return "";
        }
        return text;
    }

    private static String oneLine(String value) {
        if (value == null || value.length() == 0) {
            return "\u6682\u65e0";
        }
        return value.replace('\n', ' ').replace('\r', ' ');
    }

    private static class WidgetIdiom {
        final String text;
        final String pinyin;
        final String meaning;
        final String example;

        WidgetIdiom(String text, String pinyin, String meaning, String example) {
            this.text = text;
            this.pinyin = pinyin;
            this.meaning = meaning;
            this.example = example;
        }
    }
}
