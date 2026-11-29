package com.limitbreak.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class HabitXPTest {
    @Test fun preservesMobileUncappedStreakFormula() {
        assertEquals(29, HabitXP.reward(29, 1))
        assertEquals(39, HabitXP.reward(29, 2))
        assertEquals(69, HabitXP.reward(29, 5))
        assertEquals(110, HabitXP.reward(29, 9))
    }

    @Test fun matchesSharedHabitFixtures() {
        val fixtures = File("../fixtures/mobile-habit-xp.csv").takeIf { it.exists() }
            ?: File("../../fixtures/mobile-habit-xp.csv")
        fixtures.readLines().drop(1).filter { it.isNotBlank() }.forEach { line ->
            val (difficulty, streak, xp) = line.split(",").map { it.trim().toInt() }
            assertEquals("difficulty $difficulty, streak $streak", xp, HabitXP.reward(TaskXP.reward(difficulty), streak))
        }
    }
}
