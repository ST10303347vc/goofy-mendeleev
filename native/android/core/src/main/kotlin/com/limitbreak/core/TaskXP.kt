package com.limitbreak.core

/** Matches the existing mobile calcXpFromDifficulty for integer difficulties. */
object TaskXP {
    fun reward(difficulty: Int): Int = 5 + difficulty.coerceIn(1, 10) * 8
}
