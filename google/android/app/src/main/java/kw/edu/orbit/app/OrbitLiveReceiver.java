package kw.edu.orbit.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** The notification's own «افحص الآن» and «أخفِ» (swiping it away hides this incident too). */
public class OrbitLiveReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (OrbitLiveNotice.HIDE.equals(intent.getAction())) OrbitLiveNotice.hide(context, intent.getLongExtra(OrbitLiveNotice.SINCE, 0));
        else if (OrbitLiveNotice.CHECK.equals(intent.getAction())) OrbitLiveNotice.scheduleCheck(context);
    }
}
