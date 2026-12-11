package kw.edu.orbit.app;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public class OrbitLiveLogicTest {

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
