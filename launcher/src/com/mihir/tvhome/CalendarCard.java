package com.mihir.tvhome;

import android.Manifest;
import android.accounts.Account;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.ContentObserver;
import android.database.Cursor;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.CalendarContract;
import android.text.TextUtils;
import android.text.format.DateFormat;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TimeZone;

/**
 * Upcoming events card under the clock. Reads events from the TV's own calendar provider (kept in sync by the
 * Google account on the TV), so the launcher needs no network access. Shows only events that haven't
 * started yet, from today through the following days, each with its date, DAYS_SHOWN days in total. Calendars are chosen by owner account (R.array.calendar_owners).
 */
final class CalendarCard extends LinearLayout {
    private static final String TAG = "tvhome";
    private static final long DAY = 24L * 60 * 60 * 1000;
    private static final int DAYS_SHOWN = 7; // including today
    private static final long SYNC_EVERY_MS = 15 * 60 * 1000;

    private final Set<String> owners = new HashSet<>();
    private final int maxEvents;
    private final TextView label;
    private final LinearLayout rows;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable refresh = this::refresh;
    private final ContentObserver observer = new ContentObserver(handler) {
        @Override public void onChange(boolean selfChange) {
            // A sync touches many rows; refresh once it settles.
            handler.removeCallbacks(refresh);
            handler.postDelayed(refresh, 800);
        }
    };
    private boolean observing;
    private long lastSyncRequest;

    private static final class Ev {
        final long start, end; final boolean allDay; final String title;
        Ev(long s, long e, boolean a, String t) { start = s; end = e; allDay = a; title = t; }
    }

    CalendarCard(Context c, String[] ownerAccounts, int maxEvents) {
        super(c);
        for (String o : ownerAccounts) if (!TextUtils.isEmpty(o)) owners.add(o.trim().toLowerCase(Locale.ROOT));
        this.maxEvents = Math.max(1, maxEvents);
        setOrientation(VERTICAL);
        setPadding(dp(14), dp(10), dp(14), dp(10));
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(14));
        bg.setColor(0x59000000);
        bg.setStroke(dp(1), 0x26FFFFFF);
        setBackground(bg);

        label = text(9, "sans-serif-medium", 0x99FFFFFF);
        label.setLetterSpacing(0.22f);
        label.setPadding(0, 0, dp(8), 0); // letterSpacing isn't counted in the measured width
        addView(label);
        rows = new LinearLayout(c);
        rows.setOrientation(VERTICAL);
        addView(rows, new LayoutParams(-1, -2));
        setVisibility(GONE);
    }

    private boolean enabled() {
        return !owners.isEmpty()
                && getContext().checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED;
    }

    /** Call from onResume. */
    void start() {
        if (!enabled()) { setVisibility(GONE); return; }
        if (!observing) {
            getContext().getContentResolver().registerContentObserver(CalendarContract.CONTENT_URI, true, observer);
            observing = true;
        }
        requestSync();
        refresh();
    }

    /** Call from onPause. */
    void stop() {
        handler.removeCallbacks(refresh);
        if (observing) {
            getContext().getContentResolver().unregisterContentObserver(observer);
            observing = false;
        }
    }

    /** Ask Google's sync adapter for fresh events, at most every 15 minutes. */
    private void requestSync() {
        long now = System.currentTimeMillis();
        if (now - lastSyncRequest < SYNC_EVERY_MS) return;
        lastSyncRequest = now;
        Bundle extras = new Bundle();
        extras.putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true);
        extras.putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true);
        for (String o : owners) {
            try {
                ContentResolver.requestSync(new Account(o, "com.google"), CalendarContract.AUTHORITY, extras);
            } catch (RuntimeException e) {
                Log.w(TAG, "calendar sync request failed for " + o, e);
            }
        }
    }

    void refresh() {
        if (!enabled()) { setVisibility(GONE); return; }
        Set<Long> ids = calendarIds();
        long now = System.currentTimeMillis();
        Calendar cal = Calendar.getInstance();
        cal.set(Calendar.HOUR_OF_DAY, 0); cal.set(Calendar.MINUTE, 0);
        cal.set(Calendar.SECOND, 0); cal.set(Calendar.MILLISECOND, 0);
        // dayStarts[i] is local midnight i days from today; the last entry is the end of the window.
        long[] dayStarts = new long[DAYS_SHOWN + 1];
        for (int i = 0; i <= DAYS_SHOWN; i++) {
            dayStarts[i] = cal.getTimeInMillis();
            cal.add(Calendar.DAY_OF_MONTH, 1);
        }

        List<List<Ev>> days = new ArrayList<>();
        for (int i = 0; i < DAYS_SHOWN; i++) days.add(new ArrayList<>());
        // A meeting both family members are in shows up in each of their calendars; list it once.
        Set<String> seen = new HashSet<>();
        if (!ids.isEmpty()) {
            // Widen the window by a day each side: all-day instances are stored at UTC midnight.
            Uri.Builder b = CalendarContract.Instances.CONTENT_URI.buildUpon();
            ContentUris.appendId(b, dayStarts[0] - DAY);
            ContentUris.appendId(b, dayStarts[DAYS_SHOWN] + DAY);
            String[] proj = {
                    CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
                    CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.TITLE,
                    CalendarContract.Instances.CALENDAR_ID, CalendarContract.Instances.SELF_ATTENDEE_STATUS};
            try (Cursor c = getContext().getContentResolver().query(b.build(), proj, null, null,
                    CalendarContract.Instances.BEGIN + " ASC")) {
                while (c != null && c.moveToNext()) {
                    if (!ids.contains(c.getLong(4))) continue;
                    if (c.getInt(5) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue;
                    boolean allDay = c.getInt(2) == 1;
                    long s = allDay ? localMidnightOfUtcDate(c.getLong(0)) : c.getLong(0);
                    long e = allDay ? localMidnightOfUtcDate(c.getLong(1)) : c.getLong(1);
                    // Only what's still ahead: timed events that have already started are dropped, and
                    // all-day events count from today on (one that began on an earlier day is left out).
                    if (allDay ? s < dayStarts[0] : s < now) continue;
                    String title = c.getString(3);
                    if (!seen.add(s + "|" + e + "|" + allDay + "|" + (title == null ? "" : title.trim()))) continue;
                    Ev ev = new Ev(s, e, allDay, TextUtils.isEmpty(title) ? "(No title)" : title.trim());
                    for (int i = 0; i < DAYS_SHOWN; i++) {
                        if (s < dayStarts[i + 1]) { days.get(i).add(ev); break; }
                    }
                }
            } catch (RuntimeException ex) {
                Log.w(TAG, "calendar query failed", ex);
            }
        }
        for (List<Ev> d : days) sortAllDayFirst(d);

        rows.removeAllViews();
        if (ids.isEmpty()) {
            label.setText("CALENDAR");
            rows.addView(row("", "Not synced to this TV yet"));
        } else {
            int hidden = fill(days, dayStarts, now);
            label.setText("NEXT " + DAYS_SHOWN + " DAYS" + (hidden > 0 ? "  ·  +" + hidden + " MORE" : ""));
            if (rows.getChildCount() == 0) rows.addView(row("", "Nothing planned"));
        }
        setVisibility(VISIBLE);
    }

    /** Adds one row per event, soonest first. Returns how many events didn't fit. */
    private int fill(List<List<Ev>> days, long[] dayStarts, long now) {
        boolean is24 = DateFormat.is24HourFormat(getContext());
        SimpleDateFormat time = new SimpleDateFormat(is24 ? "H:mm" : "h:mm a", Locale.getDefault());
        SimpleDateFormat dayDate = new SimpleDateFormat("EEE d MMM", Locale.getDefault());
        int hidden = 0;
        for (int i = 0; i < days.size(); i++) {
            String day = i == 0 ? "Today" : dayDate.format(dayStarts[i]);
            for (Ev e : days.get(i)) {
                if (rows.getChildCount() >= maxEvents) { hidden++; continue; }
                String when = e.allDay ? day + (i == 0 ? ", all day" : "") : day + "  " + time.format(e.start);
                rows.addView(row(when, e.title));
            }
        }
        return hidden;
    }

    private static void sortAllDayFirst(List<Ev> evs) {
        // Instances come back sorted by start; keep that order but lift all-day events to the top.
        List<Ev> allDay = new ArrayList<>(), timed = new ArrayList<>();
        for (Ev e : evs) (e.allDay ? allDay : timed).add(e);
        evs.clear(); evs.addAll(allDay); evs.addAll(timed);
    }

    private Set<Long> calendarIds() {
        Set<Long> ids = new HashSet<>();
        String[] proj = {CalendarContract.Calendars._ID, CalendarContract.Calendars.OWNER_ACCOUNT};
        try (Cursor c = getContext().getContentResolver().query(CalendarContract.Calendars.CONTENT_URI, proj,
                null, null, null)) {
            while (c != null && c.moveToNext()) {
                String owner = c.getString(1);
                if (owner != null && owners.contains(owner.toLowerCase(Locale.ROOT))) ids.add(c.getLong(0));
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "calendar list failed", e);
        }
        return ids;
    }

    /** All-day events are stored as UTC midnights; turn that date into local midnight. */
    private static long localMidnightOfUtcDate(long utcMs) {
        Calendar u = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
        u.setTimeInMillis(utcMs);
        Calendar l = Calendar.getInstance();
        l.clear();
        l.set(u.get(Calendar.YEAR), u.get(Calendar.MONTH), u.get(Calendar.DAY_OF_MONTH));
        return l.getTimeInMillis();
    }

    private LinearLayout row(String when, String what) {
        LinearLayout r = new LinearLayout(getContext());
        r.setGravity(Gravity.CENTER_VERTICAL);
        TextView t = text(10, "sans-serif-medium", 0xCCFFFFFF);
        t.setText(when);
        t.setSingleLine(true);
        TextView w = text(12, "sans-serif", 0xFFFFFFFF);
        w.setText(what);
        w.setSingleLine(true);
        w.setEllipsize(TextUtils.TruncateAt.END);
        if (!when.isEmpty()) r.addView(t, new LayoutParams(dp(128), -2));
        r.addView(w, new LayoutParams(0, -2, 1f));
        LayoutParams lp = new LayoutParams(-1, -2);
        lp.topMargin = dp(5);
        r.setLayoutParams(lp);
        return r;
    }

    private TextView text(float sp, String family, int color) {
        TextView t = new TextView(getContext());
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(Typeface.create(family, Typeface.NORMAL));
        t.setTextColor(color);
        t.setShadowLayer(dp(8), 0, dp(1), 0x99000000);
        return t;
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
