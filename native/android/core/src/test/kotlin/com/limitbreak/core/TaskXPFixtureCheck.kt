package com.limitbreak.core

import java.io.File

fun main(args: Array<String>) {
    require(args.size == 1) { "Pass the path to mobile-task-xp.csv" }
    val rows = File(args[0]).readLines().drop(1).filter { it.isNotBlank() }
    require(rows.isNotEmpty()) { "No fixtures found" }
    rows.forEach { row ->
        val columns = row.split(",")
        require(columns.size == 2) { "Invalid fixture: $row" }
        val difficulty = columns[0].toInt()
        val expected = columns[1].toInt()
        check(TaskXP.reward(difficulty) == expected) { "Unexpected reward for difficulty $difficulty" }
    }
    println("${rows.size} Kotlin XP fixtures passed")
}
