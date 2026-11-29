package com.limitbreak.nativeapp

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.limitbreak.core.TaskXP
import com.limitbreak.core.HabitXP
import java.time.Clock
import java.time.LocalDate
import java.util.UUID

data class NativeTask(
    val id: String,
    val title: String,
    val difficulty: Int,
    val createdAt: Long,
    val completedAt: Long?,
    val earnedXp: Int,
)

data class NativeHabit(
    val id: String,
    val title: String,
    val pillar: String,
    val difficulty: Int,
    val baseXp: Int,
    val streak: Int,
    val lastCompletedDate: String?,
)

interface TasksRepository {
    fun create(title: String, difficulty: Int): String
    fun complete(id: String): Boolean
    fun list(): List<NativeTask>
    fun createHabit(title: String, pillar: String, difficulty: Int): String
    fun checkInHabit(id: String): Boolean
    fun listHabits(): List<NativeHabit>
    fun habitEarnedXp(): Long
    fun today(): String
}

/** A separate preview database. Never opens or imports the existing mobile stores. */
class TaskStore(context: Context, name: String = "native-tasks-v1.db", private val clock: Clock = Clock.systemUTC()) :
    SQLiteOpenHelper(context.applicationContext, name, null, 2), TasksRepository {
    override fun onConfigure(db: SQLiteDatabase) { db.setForeignKeyConstraintsEnabled(true) }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("""
            CREATE TABLE tasks (
                id TEXT PRIMARY KEY NOT NULL,
                title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 200),
                difficulty INTEGER NOT NULL CHECK(difficulty BETWEEN 1 AND 10),
                created_at INTEGER NOT NULL,
                completed_at INTEGER,
                earned_xp INTEGER NOT NULL DEFAULT 0,
                CHECK((completed_at IS NULL AND earned_xp = 0) OR
                    (completed_at IS NOT NULL AND earned_xp > 0))
            )
        """.trimIndent())
        createHabitTables(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        check(oldVersion == 1 && newVersion == 2) { "No migration defined from schema $oldVersion to $newVersion" }
        createHabitTables(db)
    }

    private fun createHabitTables(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE habits (
            id TEXT PRIMARY KEY NOT NULL,
            title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 1 AND 200),
            pillar TEXT NOT NULL CHECK(pillar IN ('physical','mental','wealth','vitality')),
            difficulty INTEGER NOT NULL CHECK(difficulty BETWEEN 1 AND 10),
            base_xp INTEGER NOT NULL CHECK(base_xp > 0),
            streak INTEGER NOT NULL DEFAULT 0 CHECK(streak >= 0),
            last_completed_date TEXT,
            created_at INTEGER NOT NULL
        )""")
        db.execSQL("""CREATE TABLE habit_check_ins (
            habit_id TEXT NOT NULL REFERENCES habits(id),
            day TEXT NOT NULL,
            completed_at INTEGER NOT NULL,
            earned_xp INTEGER NOT NULL CHECK(earned_xp > 0),
            PRIMARY KEY(habit_id, day)
        )""")
    }

    override fun today(): String = LocalDate.now(clock).toString()

    override fun createHabit(title: String, pillar: String, difficulty: Int): String {
        val cleanTitle = title.trim()
        require(cleanTitle.length in 1..200) { "Enter a habit title of 1–200 characters." }
        require(pillar in listOf("physical", "mental", "wealth", "vitality"))
        require(difficulty in 1..10)
        val id = UUID.randomUUID().toString()
        writableDatabase.insertOrThrow("habits", null, ContentValues().apply {
            put("id", id); put("title", cleanTitle); put("pillar", pillar)
            put("difficulty", difficulty); put("base_xp", TaskXP.reward(difficulty))
            put("created_at", clock.millis())
        })
        return id
    }

    override fun checkInHabit(id: String): Boolean {
        val db = writableDatabase
        val day = LocalDate.now(clock)
        db.beginTransaction()
        try {
            val habit = db.rawQuery(
                "SELECT base_xp, streak, last_completed_date FROM habits WHERE id = ?", arrayOf(id)
            ).use { cursor ->
                if (!cursor.moveToFirst()) null else Triple(cursor.getInt(0), cursor.getInt(1),
                    if (cursor.isNull(2)) null else LocalDate.parse(cursor.getString(2)))
            }
            // Reject repeated and backdated check-ins. Unique day key is a second guard.
            if (habit == null || (habit.third != null && !day.isAfter(habit.third))) {
                db.setTransactionSuccessful()
                return false
            }
            val streak = if (habit.third == day.minusDays(1)) habit.second + 1 else 1
            db.insertOrThrow("habit_check_ins", null, ContentValues().apply {
                put("habit_id", id); put("day", day.toString()); put("completed_at", clock.millis())
                put("earned_xp", HabitXP.reward(habit.first, streak))
            })
            db.update("habits", ContentValues().apply {
                put("streak", streak); put("last_completed_date", day.toString())
            }, "id = ?", arrayOf(id))
            db.setTransactionSuccessful()
            return true
        } finally { db.endTransaction() }
    }

    override fun listHabits(): List<NativeHabit> = readableDatabase.rawQuery(
        "SELECT id, title, pillar, difficulty, base_xp, streak, last_completed_date FROM habits ORDER BY created_at, id", null
    ).use { cursor -> buildList {
        while (cursor.moveToNext()) add(NativeHabit(cursor.getString(0), cursor.getString(1), cursor.getString(2),
            cursor.getInt(3), cursor.getInt(4), cursor.getInt(5), if (cursor.isNull(6)) null else cursor.getString(6)))
    } }

    override fun habitEarnedXp(): Long = readableDatabase.rawQuery(
        "SELECT COALESCE(SUM(earned_xp), 0) FROM habit_check_ins", null
    ).use { it.moveToFirst(); it.getLong(0) }

    override fun create(title: String, difficulty: Int): String {
        val cleanTitle = title.trim()
        require(cleanTitle.length in 1..200) { "Enter a task title of 1–200 characters." }
        require(difficulty in 1..10) { "Choose a difficulty from 1 to 10." }
        val id = UUID.randomUUID().toString()
        writableDatabase.insertOrThrow("tasks", null, ContentValues().apply {
            put("id", id); put("title", cleanTitle); put("difficulty", difficulty)
            put("created_at", System.currentTimeMillis())
        })
        return id
    }

    /** Completion and reward are one transaction, guarded against duplicate taps/retries. */
    override fun complete(id: String): Boolean {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val difficulty = db.rawQuery(
                "SELECT difficulty FROM tasks WHERE id = ? AND completed_at IS NULL", arrayOf(id)
            ).use { if (it.moveToFirst()) it.getInt(0) else null }
            val changed = if (difficulty == null) false else db.update("tasks", ContentValues().apply {
                put("completed_at", System.currentTimeMillis())
                put("earned_xp", TaskXP.reward(difficulty))
            }, "id = ? AND completed_at IS NULL", arrayOf(id)) == 1
            db.setTransactionSuccessful()
            return changed
        } finally { db.endTransaction() }
    }

    override fun list(): List<NativeTask> = readableDatabase.rawQuery(
        "SELECT id, title, difficulty, created_at, completed_at, earned_xp FROM tasks " +
            "ORDER BY completed_at IS NOT NULL, created_at DESC, id", null
    ).use { cursor ->
        buildList {
            while (cursor.moveToNext()) add(NativeTask(
                cursor.getString(0), cursor.getString(1), cursor.getInt(2), cursor.getLong(3),
                if (cursor.isNull(4)) null else cursor.getLong(4), cursor.getInt(5)
            ))
        }
    }
}
