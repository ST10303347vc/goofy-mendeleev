using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using LimitBreak.Windows.Core;

namespace LimitBreak.Windows;

public partial class MainWindow : Window
{
    private DesktopBackend? backend;
    private readonly string? repository;
    private readonly string python;
    private bool closing;
    private bool busy;
    private Task? startup;
    private sealed record TaskRow(DesktopTask Task, int Depth)
    {
        public string Label => $"{(Task.Completed != 0 ? "✓" : "○")} {Task.Title}";
        public string Detail => $"{(Task.Completed != 0 ? "Completed" : "Open")}{(Task.IsPriority != 0 ? " · Priority" : "")}{(string.IsNullOrEmpty(Task.RepeatInterval) ? "" : " · Repeats " + Task.RepeatInterval)}";
        public Thickness Indent => new(Depth * 18, 0, 0, 0);
    }
    private TaskRow? Selected => Tasks.SelectedItem as TaskRow;
    private sealed record HabitRow(DesktopHabit Habit)
    {
        public string Title => Habit.Title;
        public string Detail => Habit.Kind == "build"
            ? $"Build · {Habit.Streak} day streak · {(Habit.CheckedToday ? "Checked in today" : "Not checked in today") }"
            : $"Quit · {Habit.Streak} clean days · {(Habit.LapsedToday ? "Lapse recorded today" : "Next clean day: " + Habit.NextCleanDayPoints + " points")}";
    }
    private HabitRow? SelectedHabit => Habits.SelectedItem as HabitRow;

    public MainWindow(string? repository, string python)
    {
        InitializeComponent();
        (this.repository, this.python) = (repository, python);
        DataPath.Text = "Preview database: " + DesktopBackend.PreviewDatabasePath;
        Loaded += (_, _) => startup = StartAsync();
        Closing += CloseAsync;
    }

    private async Task StartAsync()
    {
        try
        {
            backend = await DesktopBackend.StartAsync(DesktopBackend.FindRepository(repository), python, DesktopBackend.PreviewDatabasePath);
            await RefreshAsync();
            Workspace.IsEnabled = true;
            TaskTitle.Focus();
        }
        catch (Exception error)
        {
            Status.Text = "Could not open preview: " + error.Message + " Install Python and requirements.txt, then reopen the app.";
        }
    }

    private async Task RefreshAsync()
    {
        var selectedId = Selected?.Task.Id;
        var tasks = await backend!.TasksAsync();
        var stats = await backend.StatsAsync();
        var rows = new List<TaskRow>();
        void AddRows(IEnumerable<DesktopTask> entries, int depth)
        {
            foreach (var task in entries)
            {
                rows.Add(new TaskRow(task, depth));
                if (task.SubTasks is not null) AddRows(task.SubTasks, depth + 1);
            }
        }
        AddRows(tasks, 0);
        Tasks.ItemsSource = rows;
        Tasks.SelectedItem = rows.FirstOrDefault(row => row.Task.Id == selectedId);
        Points.Text = stats.TaskPoints.ToString("N0");
        var habitId = SelectedHabit?.Habit.Id;
        var habits = (await backend.HabitsAsync()).Select(habit => new HabitRow(habit)).ToList();
        Habits.ItemsSource = habits;
        Habits.SelectedItem = habits.FirstOrDefault(row => row.Habit.Id == habitId);
        var water = await backend.WaterAsync();
        WaterSummary.Text = $"{water.TotalMl:N0} ml · {water.Count} completed bottles · {water.Date}";
        WaterProgress.Maximum = water.BottleMl * 3;
        WaterProgress.Value = water.TotalMl;
        WaterTierLabel.Text = water.NextTier is null ? "Best tier reached" : $"{water.Tier ?? "Getting started"} · Next: {water.NextTier.Name} at {water.NextTier.TotalMl:N0} ml";
        WaterButton.Content = $"Log {water.StepMl} ml";
        WaterButton.IsEnabled = water.NextTier is not null;
        Status.Text = rows.Count == 0 ? "No tasks yet. Add your first next step." : $"{rows.Count(row => row.Task.Completed == 0)} open · {rows.Count(row => row.Task.Completed != 0)} completed";
    }

    private async Task RunAsync(Func<Task> action)
    {
        if (busy || backend is null) return;
        busy = true;
        Workspace.IsEnabled = false;
        try { await action(); }
        catch (Exception error) { Status.Text = "Could not finish: " + error.Message + " Refresh to check the saved state before retrying."; }
        finally { busy = false; Workspace.IsEnabled = !closing; }
    }

    private async void RefreshClick(object sender, RoutedEventArgs e) => await RunAsync(RefreshAsync);
    private async void AddClick(object sender, RoutedEventArgs e)
    {
        var title = TaskTitle.Text.Trim();
        if (title.Length == 0) { Status.Text = "Enter a task title."; TaskTitle.Focus(); return; }
        if (AsStep.IsChecked == true && Selected is null) { Status.Text = "Select the parent task first."; return; }
        var parentId = AsStep.IsChecked == true ? Selected!.Task.Id : (long?)null;
        await RunAsync(async () =>
        {
            await backend!.CreateAsync(title, TaskNotes.Text, parentId,
                Repeat.SelectedIndex switch { 1 => "daily", 2 => "weekly", _ => null }, Priority.IsChecked == true);
            TaskTitle.Clear(); TaskNotes.Clear();
            await RefreshAsync();
        });
    }

    private async void CompleteClick(object sender, RoutedEventArgs e) => await ChangeCompletionAsync(true);
    private async void ReopenClick(object sender, RoutedEventArgs e) => await ChangeCompletionAsync(false);
    private async Task ChangeCompletionAsync(bool completed)
    {
        if (Selected is not { } row) return;
        await RunAsync(async () => { await backend!.CompleteAsync(row.Task.Id, completed); await RefreshAsync(); });
    }

    private void SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        SelectionTitle.Text = Selected?.Task.Title ?? "Select a task to see its notes.";
        SelectionNotes.Text = Selected?.Task.Description ?? "";
        CompleteButton.IsEnabled = Selected?.Task.Completed == 0;
        ReopenButton.IsEnabled = Selected is not null && Selected.Task.Completed != 0;
    }

    private async void WaterClick(object sender, RoutedEventArgs e)
    {
        // Disable until a successful read: this endpoint increments and is not retry-safe.
        WaterButton.IsEnabled = false;
        await RunAsync(async () => { await backend!.LogWaterStepAsync(); await RefreshAsync(); });
    }

    private async void AddHabitClick(object sender, RoutedEventArgs e)
    {
        var title = HabitTitle.Text.Trim();
        if (title.Length == 0) { Status.Text = "Enter a habit name."; HabitTitle.Focus(); return; }
        await RunAsync(async () =>
        {
            await backend!.CreateHabitAsync(title, HabitKind.SelectedIndex == 0 ? "build" : "quit");
            HabitTitle.Clear();
            await RefreshAsync();
        });
    }

    private void HabitSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        var habit = SelectedHabit?.Habit;
        HabitDetail.Text = SelectedHabit?.Detail ?? "Select a habit.";
        CheckInButton.IsEnabled = habit is { Kind: "build", CheckedToday: false };
        UndoCheckInButton.IsEnabled = habit is { Kind: "build", CheckedToday: true };
        LapseButton.IsEnabled = habit is { Kind: "quit", LapsedToday: false };
    }

    private async void CheckInClick(object sender, RoutedEventArgs e) => await ChangeCheckInAsync(true);
    private async void UndoCheckInClick(object sender, RoutedEventArgs e) => await ChangeCheckInAsync(false);
    private async Task ChangeCheckInAsync(bool isChecked)
    {
        if (SelectedHabit?.Habit is not { Kind: "build" } habit) return;
        await RunAsync(async () => { await backend!.CheckInAsync(habit.Id, isChecked); await RefreshAsync(); });
    }

    private async void LapseClick(object sender, RoutedEventArgs e)
    {
        if (SelectedHabit?.Habit is not { Kind: "quit", LapsedToday: false } habit) return;
        if (MessageBox.Show(this,
                $"Record a lapse for ‘{habit.Title}’?\n\nThis resets its clean-day streak to zero and skips today. Earned points are retained. This action cannot be undone in the preview.",
                "Record a lapse", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes)
            return;
        await RunAsync(async () => { await backend!.RecordLapseAsync(habit.Id); await RefreshAsync(); });
    }

    private async void CloseAsync(object? sender, CancelEventArgs e)
    {
        if (closing) return;
        e.Cancel = true;
        closing = true;
        Workspace.IsEnabled = false;
        if (startup is not null) await startup;
        if (backend is not null)
            try { await backend.DisposeAsync(); } catch (Exception error) { System.Diagnostics.Debug.WriteLine(error); }
        Close();
    }
}
