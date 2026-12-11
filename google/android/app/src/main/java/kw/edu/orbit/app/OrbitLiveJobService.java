package kw.edu.orbit.app;

import android.app.job.JobParameters;
import android.app.job.JobService;

/** The periodic re-read of the server's reading, and the one-off «افحص الآن». */
public class OrbitLiveJobService extends JobService {

    @Override
    public boolean onStartJob(JobParameters params) {
        new Thread(() -> {
            OrbitLiveNotice.refresh(getApplicationContext(), params.getJobId() == OrbitLiveNotice.JOB_CHECK);
            jobFinished(params, false);
        }).start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }
}
