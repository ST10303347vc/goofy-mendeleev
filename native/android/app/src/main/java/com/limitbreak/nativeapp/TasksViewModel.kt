package com.limitbreak.nativeapp

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class TasksState(
    val tasks: List<NativeTask> = emptyList(),
    val busy: Boolean = true,
    val error: String? = null,
    val loaded: Boolean = false,
    val habits: List<NativeHabit> = emptyList(),
    val habitXp: Long = 0,
    val today: String = "",
)

class TasksViewModel @JvmOverloads constructor(
    application: Application,
    private val store: TasksRepository = TaskStore(application),
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : AndroidViewModel(application) {
    private val mutableState = MutableStateFlow(TasksState(busy = false))
    val state = mutableState.asStateFlow()

    init { refresh() }

    fun refresh() = operation()
    fun create(title: String, difficulty: Int, onSaved: () -> Unit) = operation(onSaved) {
        store.create(title, difficulty)
    }
    fun complete(id: String) = operation { store.complete(id) }
    fun createHabit(title: String, pillar: String, difficulty: Int, onSaved: () -> Unit) = operation(onSaved) {
        store.createHabit(title, pillar, difficulty)
    }
    fun checkInHabit(id: String) = operation { store.checkInHabit(id) }

    private fun operation(onSuccess: () -> Unit = {}, action: (() -> Unit)? = null) {
        // Disable controls synchronously so a second tap cannot queue a duplicate create.
        if (mutableState.value.busy) return
        mutableState.value = mutableState.value.copy(busy = true, error = null)
        viewModelScope.launch {
            if (action != null) {
                try {
                    withContext(ioDispatcher) { action() }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    mutableState.value = mutableState.value.copy(
                        busy = false, error = "Could not save changes. Please try again."
                    )
                    return@launch
                }
                // Acknowledge the committed write before any read can fail. Creation
                // dialogs close here, so Retry below can only reload, never recreate.
                onSuccess()
            }
            try {
                val nextState = withContext(ioDispatcher) {
                    TasksState(tasks = store.list(), habits = store.listHabits(), habitXp = store.habitEarnedXp(),
                        today = store.today(), busy = false, loaded = true)
                }
                mutableState.value = nextState
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                mutableState.value = mutableState.value.copy(
                    busy = false, error = if (action != null)
                        "Changes saved, but the list could not be refreshed. Retry refresh."
                    else "Could not load tasks and habits. Retry refresh."
                )
            }
        }
    }
    // SQLiteOpenHelper remains application scoped for in-flight IO during activity recreation.
}
