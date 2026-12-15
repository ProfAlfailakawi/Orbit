package kw.edu.orbit.app;

/**
 * Pure decisions for the ongoing «برنامج متوقف» notification (Android's counterpart of the iPhone Live Activity).
 * No Android types, so the unit tests run it. Counts and times only: no program name, no link, no account.
 */
final class OrbitLiveLogic {

    private OrbitLiveLogic() {}

    /** Missing/expired web authentication is not the same as the user's explicit sign-out action. */
    static boolean shouldRevokeDeviceKey(String answer) { return "signed-out".equals(answer); }

    enum Step { NONE, SHOW, ALERT, RECOVERED, REMOVE }

    static final class Push {
        final String action;
        final long since, asOf;
        final int bad, warn, working, total, today;
        Push(String action, long since, long asOf, int bad, int warn, int working, int total, int today) {
            this.action = action; this.since = since; this.asOf = asOf;
            this.bad = bad; this.warn = warn; this.working = working; this.total = total; this.today = today;
        }
    }

    /** Only the numeric, recent, server-observed incident state may reach a system notice. */
    static Push parsePush(java.util.Map<String, String> data, long now) {
        if (data == null || !"1".equals(data.get("liveVersion")) || !"incident".equals(data.get("liveKind"))) return null;
        String action = data.get("liveAction");
        if (!("start".equals(action) || "update".equals(action) || "end".equals(action))) return null;
        try {
            long since = Long.parseLong(data.get("liveKey"));
            long asOf = Long.parseLong(data.get("liveAsOf"));
            int bad = Integer.parseInt(data.get("liveBad"));
            int warn = Integer.parseInt(data.get("liveWarn"));
            int working = Integer.parseInt(data.get("liveWorking"));
            int total = Integer.parseInt(data.get("liveTotal"));
            int today = Integer.parseInt(data.get("liveToday"));
            if (since <= 0 || since > asOf + 120_000L || asOf < now - 300_000L || asOf > now + 120_000L
                    || bad < 0 || bad > 10_000 || warn < 0 || warn > 10_000 || working < 0 || working > 10_000
                    || total < 0 || total > 10_000 || today < 0 || today > 10_000
                    || (!"end".equals(action) && bad == 0)) return null;
            return new Push(action, since, asOf, bad, warn, working, total, today);
        } catch (RuntimeException invalid) { return null; }
    }

    /**
     * previousBad: what the notification last showed (0: nothing up). since: when the server first saw this incident.
     * hiddenSince: the incident the person hid (or swiped away). One sound when programs go down and when all are back.
     */
    static Step decide(int previousBad, int bad, long since, long hiddenSince) {
        if (bad > 0) {
            if (since != 0 && since == hiddenSince) return Step.NONE;
            return bad > previousBad ? Step.ALERT : Step.SHOW;
        }
        return previousBad > 0 ? Step.RECOVERED : Step.REMOVE;
    }

    static String headline(int bad, boolean english) {
        if (bad <= 0) return english ? "All programs are back" : "عادت كل البرامج للعمل";
        if (english) return bad == 1 ? "1 program is down" : bad + " programs are down";
        if (bad == 1) return "برنامج واحد متوقف";
        if (bad == 2) return "برنامجان متوقفان";
        return bad <= 10 ? bad + " برامج متوقفة" : bad + " برنامجاً متوقفاً";
    }

    static String line(int working, int total, int today, long downMinutes, boolean english) {
        String counts = english ? working + " of " + total + " working" : working + " من " + total + " تعمل";
        if (downMinutes > 0) {
            String down = english ? "Down for " + downMinutes + " min"
                : downMinutes == 1 ? "توقف دقيقة" : downMinutes == 2 ? "توقف دقيقتين"
                : downMinutes <= 10 ? "توقف " + downMinutes + " دقائق" : "توقف " + downMinutes + " دقيقة";
            return down + " · " + counts;
        }
        if (today <= 0) return counts;
        return counts + " · " + (english ? "Outages today: " + today : "أعطال اليوم: " + today);
    }

    /** The device key as the page's answer holds it, handed back by evaluateJavascript as a JSON string; "" when absent. */
    static String keyFrom(String javascriptValue) {
        if (javascriptValue == null) return "";
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])").matcher(javascriptValue);
        return m.find() ? m.group() : "";
    }
}
