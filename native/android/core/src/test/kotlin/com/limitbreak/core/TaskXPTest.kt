package com.limitbreak.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class TaskXPTest {
    @Test fun matchesSharedFixtures() {
        val fixtures = File("../fixtures/mobile-task-xp.csv").takeIf { it.exists() }
            ?: File("../../fixtures/mobile-task-xp.csv")
        fixtures.readLines().drop(1).filter { it.isNotBlank() }.forEach { line ->
            val (difficulty, expected) = line.split(",").map { it.trim().toInt() }
            assertEquals("difficulty $difficulty", expected, TaskXP.reward(difficulty))
        }
    }
}
