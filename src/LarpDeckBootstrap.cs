using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Interop;

[assembly: AssemblyTitle("Larp Deck")]
[assembly: AssemblyProduct("Larp Deck")]
[assembly: AssemblyDescription("Launcher para Larp")]
[assembly: AssemblyVersion("0.1.2.0")]
[assembly: AssemblyFileVersion("0.1.2.0")]

internal static class LarpDeckApp
{
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SetCurrentProcessExplicitAppUserModelID(string appId);

    [STAThread]
    internal static void Main()
    {
        SetCurrentProcessExplicitAppUserModelID("LarpDeck.Vice.Windows");
        var folder = AppDomain.CurrentDomain.BaseDirectory;
        var script = Path.Combine(folder, "LarpDeck.ps1");
        var modules = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\Modules");
        var existingModules = Environment.GetEnvironmentVariable("PSModulePath");
        Environment.SetEnvironmentVariable("PSModulePath", modules + ";" + existingModules);

        try
        {
            if (!File.Exists(script))
            {
                throw new FileNotFoundException("Mantenha o executável na pasta completa do Larp Deck.");
            }

            var settings = InitialSessionState.CreateDefault();
            settings.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.RemoteSigned;
            using (var runspace = RunspaceFactory.CreateRunspace(settings))
            using (var shell = PowerShell.Create())
            {
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                shell.Runspace = runspace;
                shell.AddCommand(script).Invoke();
                if (shell.Streams.Error.Count > 0)
                {
                    throw new InvalidOperationException(shell.Streams.Error[0].ToString());
                }
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Larp Deck", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }
}

public static class LarpDeckWindow
{
    private const int GetMinMaxInfo = 0x0024;
    private const uint MonitorDefaultToNearest = 2;

    [StructLayout(LayoutKind.Sequential)]
    private struct Point { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo
    {
        public int Size;
        public Rect Monitor, Work;
        public uint Flags;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MinMaxInfo
    {
        public Point Reserved, MaxSize, MaxPosition, MinTrackSize, MaxTrackSize;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);

    public static void KeepMaximizedInsideWorkArea(Window window)
    {
        window.SourceInitialized += delegate
        {
            var handle = new WindowInteropHelper(window).Handle;
            HwndSource.FromHwnd(handle).AddHook(UseWorkArea);
        };
    }

    private static IntPtr UseWorkArea(IntPtr window, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message != GetMinMaxInfo) { return IntPtr.Zero; }
        var monitor = MonitorFromWindow(window, MonitorDefaultToNearest);
        var info = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
        if (monitor == IntPtr.Zero || !GetMonitorInfo(monitor, ref info)) { return IntPtr.Zero; }

        var bounds = (MinMaxInfo)Marshal.PtrToStructure(lParam, typeof(MinMaxInfo));
        bounds.MaxPosition.X = info.Work.Left - info.Monitor.Left;
        bounds.MaxPosition.Y = info.Work.Top - info.Monitor.Top;
        bounds.MaxSize.X = info.Work.Right - info.Work.Left;
        bounds.MaxSize.Y = info.Work.Bottom - info.Work.Top;
        Marshal.StructureToPtr(bounds, lParam, false);
        handled = true;
        return IntPtr.Zero;
    }
}
