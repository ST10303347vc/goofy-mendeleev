using System.Windows;

namespace LimitBreak.Windows;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        string? repo = null;
        var python = "python";
        for (var i = 0; i < e.Args.Length; i++)
        {
            if (e.Args[i] == "--repo" && i + 1 < e.Args.Length) repo = e.Args[++i];
            else if (e.Args[i] == "--python" && i + 1 < e.Args.Length) python = e.Args[++i];
            else
            {
                MessageBox.Show("Usage: LimitBreak.NativeWindows [--repo folder] [--python executable]", "Limit Break");
                Shutdown(2);
                return;
            }
        }
        MainWindow = new MainWindow(repo, python);
        MainWindow.Show();
    }
}
