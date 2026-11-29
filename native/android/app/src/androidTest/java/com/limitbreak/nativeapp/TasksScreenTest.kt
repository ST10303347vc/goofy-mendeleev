package com.limitbreak.nativeapp

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TasksScreenTest {
    @get:Rule val compose = createComposeRule()

    @Test fun futureHabitCheckInExplainsClockRollback() {
        compose.setContent {
            MaterialTheme {
                TasksScreen(TasksState(busy = false, loaded = true, today = "2026-11-28",
                    habits = listOf(NativeHabit("habit", "Read", "mental", 3, 29, 1, "2026-11-29"))),
                    onCreate = { _, _, _ -> }, onComplete = {}, onRetry = {})
            }
        }
        compose.onNodeWithText("Check-in recorded for 2026-11-29 (UTC). Check your device date; earlier check-ins are blocked.")
            .assertIsDisplayed()
        compose.onNodeWithText("Checked in today").assertDoesNotExist()
        compose.onNodeWithText("Check in Read").assertDoesNotExist()
    }

    @Test fun createsAndCompletesTaskThroughNativeControls() {
        val state = mutableStateOf(TasksState(busy = false, loaded = true))
        compose.setContent {
            MaterialTheme {
                TasksScreen(state.value, onCreate = { title, difficulty, saved ->
                    assertEquals(1, difficulty)
                    state.value = state.value.copy(tasks = listOf(NativeTask("test", title, difficulty, 1, null, 0)))
                    saved()
                }, onComplete = { id ->
                    assertEquals("test", id)
                    state.value = state.value.copy(tasks = state.value.tasks.map {
                        it.copy(completedAt = 2, earnedXp = 13)
                    })
                }, onRetry = {})
            }
        }
        compose.onNodeWithText("Create task").performClick()
        compose.onNodeWithText("Save task").assertIsNotEnabled()
        compose.onNodeWithText("Task title").performTextInput("Read a chapter")
        compose.onNodeWithText("Save task").performClick()
        compose.onNodeWithText("Complete Read a chapter").performClick()
        compose.onNodeWithText("13 XP earned").assertIsDisplayed()
        compose.onNodeWithText("Completed · +13 XP").assertIsDisplayed()
    }

    @Test fun createsHabitAndChecksInOnce() {
        val state = mutableStateOf(TasksState(busy = false, loaded = true, today = "2026-11-29"))
        compose.setContent {
            MaterialTheme {
                TasksScreen(state.value, onCreate = { _, _, _ -> }, onComplete = {}, onRetry = {},
                    onCreateHabit = { title, pillar, difficulty, saved ->
                        assertEquals("vitality", pillar)
                        assertEquals(3, difficulty)
                        state.value = state.value.copy(habits = listOf(NativeHabit("habit", title, pillar, difficulty, 29, 0, null)))
                        saved()
                    }, onCheckInHabit = {
                        state.value = state.value.copy(habitXp = 29, habits = state.value.habits.map {
                            it.copy(streak = 1, lastCompletedDate = "2026-11-29")
                        })
                    })
            }
        }
        compose.onNodeWithText("Create habit").performClick()
        compose.onNodeWithText("Save habit").assertIsNotEnabled()
        compose.onNodeWithText("Habit title").performTextInput("Drink water")
        compose.onNodeWithText("Save habit").performClick()
        compose.onNodeWithText("Check in Drink water").performClick()
        compose.onNodeWithText("29 XP earned").assertIsDisplayed()
        compose.onNodeWithText("Checked in today").assertIsDisplayed()
        compose.onNodeWithText("Check in Drink water").assertDoesNotExist()
    }
}
