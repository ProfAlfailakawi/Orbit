package kw.edu.orbit.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertNotNull;

import org.junit.Test;

public class OrbitLiveLogicTest {

    @Test public void onlyExplicitSignOutRevokesTheBackgroundNotificationKey() {
        org.junit.Assert.assertTrue(OrbitLiveLogic.shouldRevokeDeviceKey("signed-out"));
        org.junit.Assert.assertFalse(OrbitLiveLogic.shouldRevokeDeviceKey("out"));
        org.junit.Assert.assertFalse(OrbitLiveLogic.shouldRevokeDeviceKey("demo"));
        org.junit.Assert.assertFalse(OrbitLiveLogic.shouldRevokeDeviceKey("unknown"));
    }

    @Test public void fcmPayloadRejectsStaleAndFreeTextFields() {
        long now = 1_800_000_000_000L;
        java.util.Map<String, String> data = new java.util.HashMap<>();
        data.put("liveVersion", "1"); data.put("liveKind", "incident"); data.put("liveAction", "start");
        data.put("liveKey", String.valueOf(now - 60_000)); data.put("liveAsOf", String.valueOf(now));
        data.put("liveBad", "1"); data.put("liveWarn", "0"); data.put("liveWorking", "2");
        data.put("liveTotal", "3"); data.put("liveToday", "1");
        assertNotNull(OrbitLiveLogic.parsePush(data, now));
        assertNull(OrbitLiveLogic.parsePush(data, now + 301_000));
        data.put("liveBad", "person@example.com");
        assertNull(OrbitLiveLogic.parsePush(data, now));
    }

    @Test
    public void oneSoundWhenDownAndWhenBack_andHiddenStaysHidden() {
        assertEquals(OrbitLiveLogic.Step.ALERT, OrbitLiveLogic.decide(0, 1, 100, 0));
        assertEquals(OrbitLiveLogic.Step.SHOW, OrbitLiveLogic.decide(1, 1, 100, 0));
        assertEquals(OrbitLiveLogic.Step.ALERT, OrbitLiveLogic.decide(1, 2, 100, 0));
        assertEquals(OrbitLiveLogic.Step.NONE, OrbitLiveLogic.decide(0, 2, 100, 100));
        assertEquals(OrbitLiveLogic.Step.ALERT, OrbitLiveLogic.decide(0, 1, 200, 100));
        assertEquals(OrbitLiveLogic.Step.RECOVERED, OrbitLiveLogic.decide(2, 0, 0, 0));
        assertEquals(OrbitLiveLogic.Step.REMOVE, OrbitLiveLogic.decide(0, 0, 0, 0));
    }

    @Test
    public void theWordsCarryCountsAndTimesOnly() {
        assertEquals("برنامجان متوقفان", OrbitLiveLogic.headline(2, false));
        assertEquals("3 من 5 تعمل · أعطال اليوم: 2", OrbitLiveLogic.line(3, 5, 2, 0, false));
        assertEquals("توقف 14 دقيقة · 5 من 5 تعمل", OrbitLiveLogic.line(5, 5, 0, 14, false));
    }

    @Test
    public void theKeyIsTakenFromThePagesAnswerOrNotAtAll() {
        String key = new String(new char[64]).replace('\0', 'a');
        assertEquals(key, OrbitLiveLogic.keyFrom("\"{\\\"key\\\":\\\"" + key + "\\\"}\""));
        assertEquals("", OrbitLiveLogic.keyFrom("\"\""));
        assertEquals("", OrbitLiveLogic.keyFrom(null));
    }
}
