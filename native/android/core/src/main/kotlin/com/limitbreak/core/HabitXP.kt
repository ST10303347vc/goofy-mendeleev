package com.limitbreak.core

import kotlin.math.floor

/** Matches completeDailyHabit in the current mobile Tasks store (uncapped). */
object HabitXP {
    fun reward(baseXp: Int, streak: Int): Int {
        require(baseXp > 0 && streak > 0)
        return floor(baseXp * (1 + (streak - 1) * 0.35)).toInt()
    }
}
