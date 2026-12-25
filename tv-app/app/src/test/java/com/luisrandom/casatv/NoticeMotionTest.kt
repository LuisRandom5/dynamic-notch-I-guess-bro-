package com.luisrandom.casatv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NoticeMotionTest {
    @Test fun entersFromNothingBouncesAndSettles() {
        assertEquals(0f, NoticeMotion.entering(0f).expansion, 0.001f)
        assertEquals(0f, NoticeMotion.entering(150f).content, 0f)
        assertTrue((0..420 step 10).any { NoticeMotion.entering(it.toFloat()).expansion > 1.05f })
        assertEquals(NoticeMotion.Frame(1f, 1f), NoticeMotion.entering(NoticeMotion.ENTRANCE.toFloat()))
    }

    @Test fun leavesContentFirst() {
        assertEquals(NoticeMotion.Frame(1f, 1f), NoticeMotion.leaving(0f))
        assertTrue(NoticeMotion.leaving(60f).let { it.content == 0f && it.expansion > 0.8f })
        assertEquals(0f, NoticeMotion.leaving(NoticeMotion.EXIT.toFloat()).expansion, 0.001f)
    }
}
