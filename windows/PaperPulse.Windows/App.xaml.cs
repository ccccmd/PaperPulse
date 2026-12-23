using System;
using System.Linq;
using System.Threading;
using System.Windows;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;

namespace PaperPulse.Windows
{
    public partial class App : Application
    {
        private const string SingleInstanceMutexName = @"Local\PaperPulse.DesktopWidget.SingleInstance";
        private const string SecondInstanceSummonEventName = @"Local\PaperPulse.DesktopWidget.SummonEvent";

        private Mutex? _singleInstanceMutex;
        private EventWaitHandle? _summonEvent;
        private RegisteredWaitHandle? _summonWaitRegistration;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            // 1. Automated headless CLI window mechanics verification
            if (e.Args.Any(a => string.Equals(a, "--verify-window-mechanics", StringComparison.OrdinalIgnoreCase)))
            {
                var code = PaperPulse.Windows.MainWindow.RunAutomatedWindowMechanicsVerification();
                Environment.Exit(code);
                return;
            }

            // 2. Automated 2x Retina snapshot rendering
            var snapArg = e.Args.FirstOrDefault(a => a.StartsWith("--render-snapshots=", StringComparison.OrdinalIgnoreCase));
            if (snapArg != null)
            {
                var outDir = snapArg.Substring("--render-snapshots=".Length).Trim('"');
                var code = PaperPulse.Windows.MainWindow.RenderHeadlessSnapshots(outDir);
                Environment.Exit(code);
                return;
            }

            // 3. Normal Desktop Widget Launch (single-instance guard + cross-instance summon to active cursor monitor!)
            _singleInstanceMutex = new Mutex(true, SingleInstanceMutexName, out var isNewInstance);
            if (!isNewInstance)
            {
                try
                {
                    using var existingEvent = EventWaitHandle.OpenExisting(SecondInstanceSummonEventName);
                    existingEvent.Set();
                }
                catch
                {
                    // Ignore if primary instance is still initializing
                }
                Shutdown(0);
                return;
            }

            if (!string.IsNullOrEmpty(Environment.ProcessPath) &&
                System.IO.Path.GetDirectoryName(Environment.ProcessPath) is { Length: > 0 } exeDir &&
                System.IO.Directory.Exists(exeDir))
            {
                try
                {
                    Environment.CurrentDirectory = exeDir;
                }
                catch
                {
                    // Non-fatal if working directory cannot be changed
                }
            }

            var dataService = new PaperPulseDataService();
            var store = new PaperPulseStore(dataService);
            store.ReconcileLaunchAtLoginOnStartup();
            var mainWindow = new MainWindow(store, dataService, headlessMode: false);
            MainWindow = mainWindow;

            _summonEvent = new EventWaitHandle(false, EventResetMode.AutoReset, SecondInstanceSummonEventName);
            _summonWaitRegistration = ThreadPool.RegisterWaitForSingleObject(
                _summonEvent,
                (_, _) => Dispatcher.InvokeAsync(() => mainWindow.SummonWindowToCursorScreen()),
                null,
                -1,
                executeOnlyOnce: false);

            if (store.Preferences.WindowPinMode == WindowPinMode.HotkeyOverlay)
            {
                // Ensure HWND is created so global hotkey Ctrl+Shift+D & System Tray work while hidden
                var helper = new System.Windows.Interop.WindowInteropHelper(mainWindow);
                helper.EnsureHandle();
            }
            else
            {
                mainWindow.Show();
            }

            // Silent background remote feed sync on startup
            _ = store.RefreshRemoteFeedsAsync(silent: true);
        }

        protected override void OnExit(ExitEventArgs e)
        {
            try
            {
                _summonWaitRegistration?.Unregister(null);
                _summonEvent?.Dispose();
                _singleInstanceMutex?.ReleaseMutex();
                _singleInstanceMutex?.Dispose();
            }
            catch
            {
                // Ignore if mutex was not owned by current thread
            }
            base.OnExit(e);
        }
    }
}
