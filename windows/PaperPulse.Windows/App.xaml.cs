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
        private Mutex? _singleInstanceMutex;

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

            // 3. Normal Desktop Widget Launch (single-instance guard)
            _singleInstanceMutex = new Mutex(true, @"Local\PaperPulse.DesktopWidget.SingleInstance", out var isNewInstance);
            if (!isNewInstance)
            {
                Shutdown(0);
                return;
            }

            var dataService = new PaperPulseDataService();
            var store = new PaperPulseStore(dataService);
            var mainWindow = new MainWindow(store, dataService, headlessMode: false);
            MainWindow = mainWindow;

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
