using LimitBreak.Windows.Core;
using System.Diagnostics;

var root = DesktopBackend.FindRepository(args.Length > 0 ? args[0] : null);
var directory = Path.Combine(Path.GetTempPath(), "limitbreak-native-windows-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(directory);
var database = Path.Combine(directory, "tracker.db");
var python = args.Length > 1 ? args[1] : "python";
void Check(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
    Console.WriteLine("PASS " + message);
}
try
{
    Check(System.Text.Json.JsonSerializer.Deserialize<DesktopStats>("{\"task_points\":1208925819614629174706176}")!.TaskPoints.ToString() == "1208925819614629174706176",
        "large quit point balances retain exact integer precision");
    long taskId;
    long buildId = 0, quitId = 0;
    await using (var api = await DesktopBackend.StartAsync(root, python, database))
    {
        Check((await api.TasksAsync()).Count == 0, "isolated empty task store");
        Check((await api.StatsAsync()).TaskPoints == 0, "initial points");
        var task = await api.CreateAsync("Native smoke task", "Notes survive restart", null, null, true);
        taskId = task.Id;
        await api.CompleteAsync(task.Id, true);
        await api.CompleteAsync(task.Id, true);
        Check((await api.StatsAsync()).TaskPoints == 2, "completion retries award exactly two desktop points");
    }
    await using (var api = await DesktopBackend.StartAsync(root, python, database))
    {
        var saved = (await api.TasksAsync()).Single();
        Check(saved.Id == taskId && saved.Completed == 1 && saved.Description == "Notes survive restart" && saved.IsPriority == 1,
            "task identity, completion, notes and priority persist after backend restart");
        Check((await api.StatsAsync()).TaskPoints == 2, "earned points persist after restart");
        await api.CompleteAsync(taskId, false);
        await api.CompleteAsync(taskId, false);
        Check((await api.StatsAsync()).TaskPoints == 0, "reopening retries reverse only the awarded amount");
        var step = await api.CreateAsync("Step", null, taskId, null, false);
        await api.CompleteAsync(step.Id, true);
        Check((await api.StatsAsync()).TaskPoints == 2 && (await api.TasksAsync()).Single().Completed == 1,
            "step completion awards one point plus one parent point");
        await api.CompleteAsync(taskId, false);
        Check((await api.StatsAsync()).TaskPoints == 0 && (await api.TasksAsync()).Single().SubTasks!.Single().Completed == 0,
            "parent reopen resets descendants and reverses their rewards");
        await api.CompleteAsync(taskId, true);
        await api.CompleteAsync(taskId, true);
        Check((await api.StatsAsync()).TaskPoints == 2, "parent completion retries remain idempotent across descendants");
        try { await api.CreateAsync(" ", null, null, null, false); throw new InvalidOperationException("Blank title accepted"); }
        catch (IOException error) { Check(error.Message.Contains("title"), "backend validation surfaces to native client"); }

        var water = await api.WaterAsync();
        Check(water.TotalMl == 0 && water.StepMl == 150 && water.NextTier?.Name == "Minimum", "empty hydration state and server-defined increment");
        for (var index = 0; index < 9; index++) await api.LogWaterStepAsync();
        Check((await api.WaterAsync()).TotalMl == 1350 && (await api.StatsAsync()).TaskPoints == 2, "partial bottle does not award points");
        water = await api.LogWaterStepAsync();
        Check(water.TotalMl == 1500 && water.Tier == "Minimum" && (await api.StatsAsync()).TaskPoints == 3, "completed bottle awards one desktop point");
        for (var index = 0; index < 20; index++) await api.LogWaterStepAsync();
        water = await api.LogWaterStepAsync();
        Check(water.TotalMl == 4500 && water.NextTier is null && (await api.StatsAsync()).TaskPoints == 5, "water tap stops at Best without extra rewards");

        var build = await api.CreateHabitAsync("Read", "build");
        buildId = build.Id;
        Check(build.Kind == "build" && !build.CheckedToday && build.Streak == 0, "build habit starts unchecked");
        await api.CheckInAsync(buildId, true);
        build = await api.CheckInAsync(buildId, true);
        Check(build.CheckedToday && build.Streak == 1 && (await api.StatsAsync()).TaskPoints == 5, "explicit build check-in retries are idempotent and award no points");
        await api.CheckInAsync(buildId, false);
        build = await api.CheckInAsync(buildId, false);
        Check(!build.CheckedToday && build.Streak == 0, "explicit undo check-in retries remain unchecked");
        await api.CheckInAsync(buildId, true);
        var quit = await api.CreateHabitAsync("Stop smoke fixture", "quit");
        quitId = quit.Id;
        Check(quit.Streak == 0 && !quit.LapsedToday && quit.NextCleanDayPoints == "1", "quit habit starts a clean-day boundary without immediate reward");
        try { await api.CheckInAsync(quitId, true); throw new InvalidOperationException("Quit check-in accepted"); }
        catch (IOException error) { Check(error.Message.Contains("Build"), "build check-in API rejects quit habits"); }
    }

    // Advance only this disposable fixture's calendar boundary, with no backend running.
    var seed = new ProcessStartInfo(python) { UseShellExecute = false, CreateNoWindow = true };
    seed.ArgumentList.Add("-c");
    seed.ArgumentList.Add("import sqlite3,sys,datetime; d=(datetime.date.today()-datetime.timedelta(days=1)).isoformat(); c=sqlite3.connect(sys.argv[1]); c.execute('UPDATE habits SET streak=3,last_completed_at=? WHERE id=?',(d,int(sys.argv[2]))); c.execute(\"UPDATE settings SET value=? WHERE key='daily_refresh_date'\",(d,)); c.commit(); c.close()");
    seed.ArgumentList.Add(database);
    seed.ArgumentList.Add(quitId.ToString());
    using (var seedProcess = Process.Start(seed)!)
    {
        await seedProcess.WaitForExitAsync();
        Check(seedProcess.ExitCode == 0, "disposable quit calendar fixture prepared");
    }

    await using (var api = await DesktopBackend.StartAsync(root, python, database))
    {
        var habits = await api.HabitsAsync();
        Check(habits.Single(habit => habit.Id == buildId).CheckedToday && (await api.WaterAsync()).TotalMl == 4500,
            "habit check-in and hydration survive backend restart");
        var quit = habits.Single(habit => habit.Id == quitId);
        Check(quit.Streak == 4 && quit.NextCleanDayPoints == "5" && (await api.StatsAsync()).TaskPoints == 9,
            "quit calendar rollover credits exactly the completed fourth day");
        await api.HabitsAsync();
        Check((await api.StatsAsync()).TaskPoints == 9, "repeated daily reads do not duplicate quit rewards");
        quit = await api.RecordLapseAsync(quitId);
        Check(quit.Streak == 0 && quit.LapsedToday && quit.NextCleanDayPoints == "1" && (await api.StatsAsync()).TaskPoints == 9,
            "lapse resets streak, skips today and preserves previously earned points");
        quit = await api.RecordLapseAsync(quitId);
        Check(quit.Streak == 0 && quit.LapsedToday && (await api.StatsAsync()).TaskPoints == 9,
            "same-day lapse retry is harmless");
    }
    await using (var api = await DesktopBackend.StartAsync(root, python, database))
    {
        var quit = (await api.HabitsAsync()).Single(habit => habit.Id == quitId);
        Check(quit.LapsedToday && quit.Streak == 0 && (await api.StatsAsync()).TaskPoints == 9,
            "lapse boundary and earned points persist after restart without crediting today");
    }
    Console.WriteLine("Native Windows API smoke checks passed. No live database opened.");
}
finally { Directory.Delete(directory, recursive: true); }
