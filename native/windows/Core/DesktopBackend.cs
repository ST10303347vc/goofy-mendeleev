using System.Diagnostics;
using System.Numerics;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace LimitBreak.Windows.Core;

public sealed record DesktopTask(
    long Id, string Title, string? Description, int Completed,
    [property: JsonPropertyName("parent_id")] long? ParentId,
    [property: JsonPropertyName("repeat_interval")] string? RepeatInterval,
    [property: JsonPropertyName("is_priority")] int IsPriority,
    [property: JsonPropertyName("sub_tasks")] List<DesktopTask>? SubTasks);

public sealed record DesktopStats(
    [property: JsonPropertyName("task_points"), JsonConverter(typeof(ExactPointsConverter))] BigInteger TaskPoints);

// Quit rewards grow exponentially; preserve the backend's integer precision.
public sealed class ExactPointsConverter : JsonConverter<BigInteger>
{
    public override BigInteger Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        using var number = JsonDocument.ParseValue(ref reader);
        return BigInteger.Parse(number.RootElement.GetRawText(), System.Globalization.CultureInfo.InvariantCulture);
    }
    public override void Write(Utf8JsonWriter writer, BigInteger value, JsonSerializerOptions options)
        => writer.WriteRawValue(value.ToString(System.Globalization.CultureInfo.InvariantCulture));
}

public sealed record DesktopHabit(long Id, string Title, string Kind, int Streak,
    [property: JsonPropertyName("checked_today")] bool CheckedToday,
    [property: JsonPropertyName("lapsed_today")] bool LapsedToday,
    [property: JsonPropertyName("next_clean_day_points")] string? NextCleanDayPoints);

public sealed record WaterTier(string Name, [property: JsonPropertyName("total_ml")] int TotalMl);
public sealed record DesktopWater(string Date, int Count,
    [property: JsonPropertyName("total_ml")] int TotalMl,
    [property: JsonPropertyName("step_ml")] int StepMl,
    [property: JsonPropertyName("bottle_ml")] int BottleMl,
    string? Tier, [property: JsonPropertyName("next_tier")] WaterTier? NextTier);

/// <summary>Owns an isolated managed Python backend; never connects to an existing server.</summary>
public sealed class DesktopBackend : IAsyncDisposable
{
    private readonly Process process;
    private readonly HttpClient http;
    private readonly Task<string> stderr;
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private DesktopBackend(Process process, HttpClient http, Task<string> stderr)
        => (this.process, this.http, this.stderr) = (process, http, stderr);

    public static string PreviewDatabasePath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "LimitBreak", "NativeWindowsPreview", "tracker.db");

    public static string FindRepository(string? explicitPath = null)
    {
        if (explicitPath is not null)
        {
            var path = Path.GetFullPath(explicitPath);
            if (File.Exists(Path.Combine(path, "backend", "server.py"))) return path;
            throw new DirectoryNotFoundException("The repository must contain backend/server.py.");
        }
        foreach (var start in new[] { Environment.CurrentDirectory, AppContext.BaseDirectory })
            for (var dir = new DirectoryInfo(start); dir is not null; dir = dir.Parent)
                if (File.Exists(Path.Combine(dir.FullName, "backend", "server.py"))) return dir.FullName;
        throw new DirectoryNotFoundException("Start from the repository, or pass --repo followed by its folder.");
    }

    public static async Task<DesktopBackend> StartAsync(string repository, string python, string databasePath)
    {
        var start = new ProcessStartInfo(python)
        {
            WorkingDirectory = repository, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
        };
        foreach (var arg in new[] { "-u", "-m", "backend.server", "--port", "0", "--managed" })
            start.ArgumentList.Add(arg);
        // Always override the inherited database setting. The UI supplies only PreviewDatabasePath.
        start.Environment["GOOFY_DB_PATH"] = Path.GetFullPath(databasePath);
        start.Environment.Remove("GOOFY_DESKTOP_ACCESS");
        var process = Process.Start(start) ?? throw new IOException("Could not start the Python backend.");
        var stderr = process.StandardError.ReadToEndAsync();
        try
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(25));
            string? line;
            while ((line = await process.StandardOutput.ReadLineAsync(timeout.Token)) is not null)
                if (line.StartsWith("READY ", StringComparison.Ordinal) &&
                    int.TryParse(line.AsSpan(6), out var port) && port is > 0 and <= 65535)
                {
                    var client = new HttpClient(new HttpClientHandler { UseProxy = false })
                    {
                        BaseAddress = new Uri($"http://127.0.0.1:{port}/"), Timeout = TimeSpan.FromSeconds(15)
                    };
                    return new DesktopBackend(process, client, stderr);
                }
            throw new IOException("Backend stopped before it was ready. " + await stderr);
        }
        catch
        {
            if (!process.HasExited) process.Kill(entireProcessTree: true);
            process.Dispose();
            throw;
        }
    }

    public Task<List<DesktopTask>> TasksAsync() => GetAsync<List<DesktopTask>>("api/tasks");
    public Task<DesktopStats> StatsAsync() => GetAsync<DesktopStats>("api/stats");
    public Task<List<DesktopHabit>> HabitsAsync() => GetAsync<List<DesktopHabit>>("api/habits");
    public Task<DesktopWater> WaterAsync() => GetAsync<DesktopWater>("api/water/today");

    public async Task<DesktopHabit> CreateHabitAsync(string title, string kind)
    {
        using var response = await http.PostAsJsonAsync("api/habits", new { title, kind });
        return await ReadAsync<DesktopHabit>(response);
    }

    public async Task<DesktopHabit> CheckInAsync(long id, bool isChecked)
    {
        using var response = await http.PutAsJsonAsync($"api/habits/{id}/check-in", new { @checked = isChecked });
        return await ReadAsync<DesktopHabit>(response);
    }

    public async Task<DesktopHabit> RecordLapseAsync(long id)
    {
        using var response = await http.PutAsJsonAsync($"api/habits/{id}/fumble", new { });
        return await ReadAsync<DesktopHabit>(response);
    }

    // Increment API: callers must never automatically retry an uncertain result.
    public async Task<DesktopWater> LogWaterStepAsync()
    {
        using var response = await http.PostAsJsonAsync("api/water/tap", new { });
        return await ReadAsync<DesktopWater>(response);
    }
    public async Task<DesktopTask> CreateAsync(string title, string? notes, long? parentId, string? repeat, bool priority)
    {
        using var response = await http.PostAsJsonAsync("api/tasks", new
        {
            title, description = notes, parent_id = parentId, repeat_interval = repeat, is_priority = priority
        });
        return await ReadAsync<DesktopTask>(response);
    }

    public async Task CompleteAsync(long id, bool completed)
    {
        using var response = await http.PutAsJsonAsync($"api/tasks/{id}", new
        {
            completed, progress = completed ? 100 : 0, include_subtasks = true
        });
        await ReadAsync<DesktopTask>(response);
    }

    private async Task<T> GetAsync<T>(string path)
    {
        using var response = await http.GetAsync(path);
        return await ReadAsync<T>(response);
    }

    private static async Task<T> ReadAsync<T>(HttpResponseMessage response)
    {
        if (!response.IsSuccessStatusCode)
        {
            string message;
            try
            {
                var body = await response.Content.ReadFromJsonAsync<JsonElement>();
                message = body.GetProperty("error").GetString() ?? response.ReasonPhrase ?? "Request failed.";
            }
            catch (Exception error) when (error is JsonException or KeyNotFoundException or InvalidOperationException)
            { message = response.ReasonPhrase ?? "Request failed."; }
            throw new IOException(message);
        }
        return await response.Content.ReadFromJsonAsync<T>(Json) ?? throw new IOException("The backend returned no data.");
    }

    public async ValueTask DisposeAsync()
    {
        http.Dispose();
        try
        {
            process.StandardInput.Close();
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
            await process.WaitForExitAsync(timeout.Token);
        }
        catch (OperationCanceledException) { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        finally { process.Dispose(); }
        await stderr;
    }
}
