package com.limitbreak.nativeapp

import android.app.Application
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class TasksViewModelTest {
    private fun model(repository: FakeRepository): TasksViewModel = TasksViewModel(
        ApplicationProvider.getApplicationContext<Application>(), repository, Dispatchers.Unconfined
    ).also { settle() }

    private fun settle() { shadowOf(Looper.getMainLooper()).idle() }

    @Test fun taskCreationIsAcknowledgedBeforeFailedRefreshAndRetryOnlyReads() {
        checkCommittedCreate(habit = false)
    }

    @Test fun habitCreationIsAcknowledgedBeforeFailedRefreshAndRetryOnlyReads() {
        checkCommittedCreate(habit = true)
    }

    private fun checkCommittedCreate(habit: Boolean) {
        val repository = FakeRepository()
        val model = model(repository)
        var acknowledgments = 0
        repository.failReads = true
        val readsBeforeCreate = repository.readAttempts
        val acknowledge: () -> Unit = {
            assertEquals("Acknowledgment precedes post-save refresh", readsBeforeCreate, repository.readAttempts)
            acknowledgments++
        }
        if (habit) model.createHabit("Read", "mental", 3, acknowledge)
        else model.create("Read", 3, acknowledge)
        settle()
        assertEquals(1, acknowledgments)
        assertEquals(1, repository.writes)
        assertFalse(model.state.value.busy)
        assertEquals("Changes saved, but the list could not be refreshed. Retry refresh.", model.state.value.error)
        repository.failReads = false
        model.refresh()
        settle()
        assertEquals("Retry must never repeat a committed create", 1, repository.writes)
        assertEquals(1, acknowledgments)
        assertNull(model.state.value.error)
        assertTrue(model.state.value.loaded)
    }

    @Test fun failedTaskAndHabitCreatesRemainUnacknowledged() {
        for (habit in listOf(false, true)) {
            val repository = FakeRepository()
            val model = model(repository)
            repository.failWrites = true
            var acknowledged = false
            if (habit) model.createHabit("Read", "mental", 3) { acknowledged = true }
            else model.create("Read", 3) { acknowledged = true }
            settle()
            assertFalse(acknowledged)
            assertFalse(model.state.value.busy)
            assertEquals("Could not save changes. Please try again.", model.state.value.error)
            assertEquals(0, repository.writes)
        }
    }

    private class FakeRepository : TasksRepository {
        var failReads = false
        var failWrites = false
        var writes = 0
        var readAttempts = 0
        private fun write(): String {
            check(!failWrites) { "Simulated write failure" }
            writes++
            return "saved-$writes"
        }
        override fun create(title: String, difficulty: Int) = write()
        override fun createHabit(title: String, pillar: String, difficulty: Int) = write()
        override fun list(): List<NativeTask> {
            readAttempts++
            check(!failReads) { "Simulated read failure after commit" }
            return emptyList()
        }
        override fun complete(id: String) = true
        override fun checkInHabit(id: String) = true
        override fun listHabits() = emptyList<NativeHabit>()
        override fun habitEarnedXp() = 0L
        override fun today() = "2026-11-29"
    }
}
