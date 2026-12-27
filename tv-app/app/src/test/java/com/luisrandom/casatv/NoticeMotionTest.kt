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
        assertTrue(NoticeMotion.leaving(90f).let { it.content == 0f && it.expansion > 0.4f && it.shell == 1f })
        val end = NoticeMotion.leaving(NoticeMotion.EXIT.toFloat())
        assertEquals(0f, end.expansion, 0.001f)
        assertEquals(0f, end.shell, 0.001f)
    }

    /** Antes la cápsula todavía iba a la mitad en su último cuadro y desaparecía de golpe */
    @Test fun closesWithoutJumping() {
        val steps = (0..NoticeMotion.EXIT.toInt() step 16).map { NoticeMotion.leaving(it.toFloat()) }
        assertTrue(steps.zipWithNext().all { (a, b) -> a.expansion - b.expansion < 0.15f && a.shell - b.shell < 0.2f })
    }
}
