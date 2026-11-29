package com.limitbreak.nativeapp

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class TaskStoreTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val name = "task-store-test.db"
    private lateinit var store: TaskStore
    @Before fun setUp() { context.deleteDatabase(name); store = TaskStore(context, name) }
    @After fun tearDown() { store.close(); context.deleteDatabase(name) }

    @Test fun completionIsIdempotentAndSurvivesReopening() {
        val id = store.create("  Read a chapter  ", 7)
        assertEquals(0, store.list().single().earnedXp)
        assertTrue(store.complete(id))
        val firstCompletion = store.list().single().completedAt
        assertFalse(store.complete(id))
        assertFalse(store.complete("missing"))
        store.close()
        store = TaskStore(context, name)
        val task = store.list().single()
        assertEquals(id, task.id)
        assertEquals("Read a chapter", task.title)
        assertEquals(61, task.earnedXp)
        assertEquals(firstCompletion, task.completedAt)
    }

    @Test fun invalidInputDoesNotWrite() {
        listOf("", "   ", "x".repeat(201)).forEach { title ->
            assertThrows(IllegalArgumentException::class.java) { store.create(title, 1) }
        }
        listOf(0, 11).forEach { difficulty ->
            assertThrows(IllegalArgumentException::class.java) { store.create("Task", difficulty) }
        }
        assertTrue(store.list().isEmpty())
    }

    @Test fun everyDifficultyUsesExistingMobileReward() {
        for (difficulty in 1..10) store.complete(store.create("Task $difficulty", difficulty))
        assertEquals((1..10).map { 5 + it * 8 }.sum(), store.list().sumOf { it.earnedXp })
    }

    private fun at(day: String) {
        store.close()
        store = TaskStore(context, name, Clock.fixed(Instant.parse("${day}T12:00:00Z"), ZoneOffset.UTC))
    }

    @Test fun dailyHabitStreakRewardGapAndRestart() {
        at("2026-11-25")
        val id = store.createHabit("  Drink water  ", "vitality", 3)
        assertTrue(store.checkInHabit(id))
        assertFalse(store.checkInHabit(id))
        assertFalse(store.checkInHabit("missing"))
        assertEquals(29L, store.habitEarnedXp())
        at("2026-11-26")
        assertTrue(store.checkInHabit(id))
        assertEquals(2, store.listHabits().single().streak)
        assertEquals(68L, store.habitEarnedXp())
        at("2026-11-26")
        assertFalse(store.checkInHabit(id))
        assertEquals("Drink water", store.listHabits().single().title)
        at("2026-11-28")
        assertTrue(store.checkInHabit(id))
        assertEquals(1, store.listHabits().single().streak)
        assertEquals(97L, store.habitEarnedXp())
        at("2026-11-27")
        assertFalse(store.checkInHabit(id))
        assertEquals(97L, store.habitEarnedXp())
    }

    @Test fun habitValidationLeavesDatabaseUnchanged() {
        assertThrows(IllegalArgumentException::class.java) { store.createHabit(" ", "vitality", 3) }
        assertThrows(IllegalArgumentException::class.java) { store.createHabit("Test", "invalid", 3) }
        assertThrows(IllegalArgumentException::class.java) { store.createHabit("Test", "vitality", 11) }
        assertTrue(store.listHabits().isEmpty())
    }

    @Test fun versionOnePreviewDatabaseUpgradePreservesTasks() {
        store.close()
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { db ->
            db.execSQL("CREATE TABLE tasks (id TEXT PRIMARY KEY, title TEXT, difficulty INTEGER, created_at INTEGER, completed_at INTEGER, earned_xp INTEGER)")
            db.execSQL("INSERT INTO tasks VALUES ('original', 'Existing preview task', 3, 1, 2, 29)")
            db.version = 1
        }
        store = TaskStore(context, name)
        assertEquals(29, store.list().single().earnedXp)
        val habit = store.createHabit("New habit", "mental", 3)
        assertTrue(store.checkInHabit(habit))
        assertEquals(29L, store.habitEarnedXp())
    }
}
