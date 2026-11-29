package com.limitbreak.nativeapp

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.limitbreak.core.TaskXP
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme {
                val model: TasksViewModel = viewModel()
                val state by model.state.collectAsStateWithLifecycle()
                LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { model.refresh() }
                LaunchedEffect(model) { while (true) { delay(60_000); model.refresh() } }
                TasksScreen(state, model::create, model::complete, model::refresh,
                    model::createHabit, model::checkInHabit)
            }
        }
    }
}

@Composable
fun TasksScreen(
    state: TasksState,
    onCreate: (String, Int, () -> Unit) -> Unit,
    onComplete: (String) -> Unit,
    onRetry: () -> Unit,
    onCreateHabit: (String, String, Int, () -> Unit) -> Unit = { _, _, _, _ -> },
    onCheckInHabit: (String) -> Unit = {},
) {
    var showCreate by rememberSaveable { mutableStateOf(false) }
    var showHabitCreate by rememberSaveable { mutableStateOf(false) }
    Scaffold { insets ->
        Column(Modifier.fillMaxSize().padding(insets).padding(horizontal = 20.dp)) {
            Spacer(Modifier.height(16.dp))
            Text("Limit Break", style = MaterialTheme.typography.headlineLarge,
                modifier = Modifier.semantics { heading() })
            Text("Native preview · Local tasks and habits", style = MaterialTheme.typography.labelLarge)
            Spacer(Modifier.height(20.dp))
            Text("${state.tasks.sumOf { it.earnedXp.toLong() } + state.habitXp} XP earned",
                style = MaterialTheme.typography.headlineSmall)
            Text("${state.tasks.count { it.completedAt == null }} tasks to go")
            Spacer(Modifier.height(16.dp))
            Button(onClick = { showCreate = true }, enabled = state.loaded && !state.busy,
                modifier = Modifier.fillMaxWidth()) { Text("Create task") }
            OutlinedButton(onClick = { showHabitCreate = true }, enabled = state.loaded && !state.busy,
                modifier = Modifier.fillMaxWidth()) { Text("Create habit") }
            if (state.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            state.error?.let { error ->
                Text(error, color = MaterialTheme.colorScheme.error)
                TextButton(onClick = onRetry, enabled = !state.busy) { Text("Retry") }
            }
            if (state.loaded && state.tasks.isEmpty()) {
                Text("Your next step starts here. Create a task and earn XP when you complete it.",
                    modifier = Modifier.padding(vertical = 24.dp))
            }
            LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(12.dp),
                contentPadding = PaddingValues(vertical = 16.dp)) {
                item { Text("Daily habits · UTC days", style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.semantics { heading() }) }
                if (state.habits.isEmpty()) item { Text("Create a daily habit to build your streak.") }
                items(state.habits, key = { "habit-${it.id}" }) { habit ->
                    Card(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp)) {
                            Text(habit.title, style = MaterialTheme.typography.titleMedium)
                            Text("${habit.pillar.replaceFirstChar { it.uppercase() }} · Difficulty ${habit.difficulty} · ${habit.baseXp} base XP")
                            Text("Streak: ${habit.streak} days")
                            val done = habit.lastCompletedDate != null && habit.lastCompletedDate >= state.today
                            if (done) Text(if (habit.lastCompletedDate == state.today) "Checked in today"
                                else "Check-in recorded for ${habit.lastCompletedDate} (UTC). Check your device date; earlier check-ins are blocked.") else OutlinedButton(
                                onClick = { onCheckInHabit(habit.id) }, enabled = !state.busy,
                            ) { Text("Check in ${habit.title}") }
                        }
                    }
                }
                item { Text("Tasks", style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.semantics { heading() }) }
                items(state.tasks, key = { it.id }) { task ->
                    Card(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp)) {
                            Text(task.title, style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.SemiBold)
                            Text("Difficulty ${task.difficulty} · ${TaskXP.reward(task.difficulty)} XP")
                            if (task.completedAt != null) {
                                Text("Completed · +${task.earnedXp} XP", modifier = Modifier.padding(top = 8.dp))
                            } else {
                                OutlinedButton(onClick = { onComplete(task.id) }, enabled = !state.busy,
                                    modifier = Modifier.padding(top = 8.dp)) {
                                    Text("Complete ${task.title}")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (showCreate) CreateEntryDialog(state.busy, state.error, false, onDismiss = { showCreate = false }) { title, difficulty, _ ->
        onCreate(title, difficulty) { showCreate = false }
    }
    if (showHabitCreate) CreateEntryDialog(state.busy, state.error, true, onDismiss = { showHabitCreate = false }) { title, difficulty, pillar ->
        onCreateHabit(title, pillar, difficulty) { showHabitCreate = false }
    }
}

@Composable
private fun CreateEntryDialog(busy: Boolean, error: String?, isHabit: Boolean, onDismiss: () -> Unit,
    onSave: (String, Int, String) -> Unit) {
    val noun = if (isHabit) "habit" else "task"
    var title by rememberSaveable { mutableStateOf("") }
    var difficulty by rememberSaveable { mutableIntStateOf(if (isHabit) 3 else 1) }
    var pillar by rememberSaveable { mutableStateOf("vitality") }
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        title = { Text("Create $noun") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                OutlinedTextField(title, onValueChange = { if (it.length <= 200) title = it },
                    label = { Text("${noun.replaceFirstChar { it.uppercase() }} title") }, enabled = !busy, singleLine = true,
                    supportingText = { Text("${title.length}/200 characters") })
                Spacer(Modifier.height(16.dp))
                Text("Difficulty $difficulty · ${TaskXP.reward(difficulty)} XP")
                Slider(value = difficulty.toFloat(), onValueChange = { difficulty = it.roundToInt() },
                    valueRange = 1f..10f, steps = 8, enabled = !busy,
                    modifier = Modifier.semantics { contentDescription = "$noun difficulty" })
                if (isHabit) {
                    Text("Pillar")
                    listOf(listOf("physical", "mental"), listOf("wealth", "vitality")).forEach { pair ->
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            pair.forEach { choice ->
                                FilterChip(selected = pillar == choice, onClick = { pillar = choice },
                                    enabled = !busy, label = { Text(choice.replaceFirstChar { it.uppercase() }) })
                            }
                        }
                    }
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(title.trim(), difficulty, pillar) },
                enabled = !busy && title.isNotBlank()) { Text("Save $noun") }
        },
        dismissButton = { TextButton(onClick = onDismiss, enabled = !busy) { Text("Cancel") } },
    )
}
