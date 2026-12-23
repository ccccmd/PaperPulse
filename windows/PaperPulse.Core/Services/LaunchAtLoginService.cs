using System;
using System.Collections.Generic;
using System.IO;
using Microsoft.Win32;

namespace PaperPulse.Core.Services
{
    public interface IStartupRegistrationStore
    {
        string? GetValue(string name);
        void SetValue(string name, string command);
        void DeleteValue(string name);
    }

    /// <summary>
    /// Per-user Windows `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` registry store (zero UAC/admin required).
    /// </summary>
    public sealed class WindowsRunRegistryStore : IStartupRegistrationStore
    {
        public const string RunRegistrySubKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

        public string? GetValue(string name)
        {
            if (!OperatingSystem.IsWindows()) return null;
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistrySubKey, writable: false);
            return key?.GetValue(name) as string;
        }

        public void SetValue(string name, string command)
        {
            if (!OperatingSystem.IsWindows()) return;
            using var key = Registry.CurrentUser.CreateSubKey(RunRegistrySubKey, writable: true);
            key?.SetValue(name, command, RegistryValueKind.String);
        }

        public void DeleteValue(string name)
        {
            if (!OperatingSystem.IsWindows()) return;
            using var key = Registry.CurrentUser.OpenSubKey(RunRegistrySubKey, writable: true);
            if (key?.GetValue(name) != null)
            {
                key.DeleteValue(name, throwOnMissingValue: false);
            }
        }
    }

    /// <summary>
    /// Isolated in-memory store for deterministic unit testing without touching the host's real HKCU Run key.
    /// </summary>
    public sealed class InMemoryStartupRegistrationStore : IStartupRegistrationStore
    {
        private readonly Dictionary<string, string> _entries = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        public string? GetValue(string name) =>
            _entries.TryGetValue(name, out var val) ? val : null;

        public void SetValue(string name, string command) =>
            _entries[name] = command;

        public void DeleteValue(string name) =>
            _entries.Remove(name);
    }

    /// <summary>
    /// Manages per-user Launch-at-Login on Windows with portable `.exe` relocation self-healing.
    /// </summary>
    public sealed class LaunchAtLoginService
    {
        public const string RegistryValueName = "PaperPulse";
        public const string LaunchedAtLoginArg = "--launched-at-login";

        private readonly IStartupRegistrationStore _store;
        private readonly Func<string?> _executablePathProvider;

        public LaunchAtLoginService(
            IStartupRegistrationStore? store = null,
            Func<string?>? executablePathProvider = null)
        {
            _store = store ?? new WindowsRunRegistryStore();
            _executablePathProvider = executablePathProvider ?? (() => Environment.ProcessPath);
        }

        public static bool IsRegistrableExecutablePath(string? rawPath)
        {
            if (string.IsNullOrWhiteSpace(rawPath)) return false;
            var trimmed = rawPath.Trim().Trim('"');
            if (trimmed.Length == 0) return false;
            var stem = Path.GetFileNameWithoutExtension(trimmed);
            if (string.IsNullOrWhiteSpace(stem)) return false;
            if (string.Equals(stem, "dotnet", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(stem, "testhost", StringComparison.OrdinalIgnoreCase) ||
                stem.EndsWith(".Tests", StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }
            return true;
        }

        public static string BuildStartupCommand(string executablePath)
        {
            var clean = executablePath.Trim().Trim('"');
            return $"\"{clean}\" {LaunchedAtLoginArg}";
        }

        public static string? ExtractExecutablePath(string? rawCommand)
        {
            if (string.IsNullOrWhiteSpace(rawCommand)) return null;
            var trimmed = rawCommand.Trim();
            if (trimmed.StartsWith("\"", StringComparison.Ordinal))
            {
                var closingIdx = trimmed.IndexOf('"', 1);
                if (closingIdx > 1)
                {
                    return trimmed.Substring(1, closingIdx - 1);
                }
            }
            var spaceIdx = trimmed.IndexOf(' ');
            return spaceIdx > 0 ? trimmed.Substring(0, spaceIdx) : trimmed;
        }

        public bool IsCurrentlyRegistered()
        {
            var raw = _store.GetValue(RegistryValueName);
            return !string.IsNullOrWhiteSpace(raw);
        }

        public string? RegisteredExecutablePath() =>
            ExtractExecutablePath(_store.GetValue(RegistryValueName));

        public void SetEnabled(bool enabled)
        {
            if (enabled)
            {
                var exePath = _executablePathProvider();
                if (!IsRegistrableExecutablePath(exePath))
                {
                    throw new InvalidOperationException("未能解析有效的 PaperPulse.exe 可执行文件路径");
                }
                _store.SetValue(RegistryValueName, BuildStartupCommand(exePath!));
            }
            else
            {
                _store.DeleteValue(RegistryValueName);
            }
        }

        public bool ReconcileOnStartup(bool preferenceEnabled)
        {
            if (!preferenceEnabled) return true;
            var exePath = _executablePathProvider();
            if (!IsRegistrableExecutablePath(exePath)) return false;
            var cleanCurrent = exePath!.Trim().Trim('"');
            var registered = RegisteredExecutablePath();
            if (!IsCurrentlyRegistered() ||
                !string.Equals(registered, cleanCurrent, StringComparison.OrdinalIgnoreCase))
            {
                try
                {
                    _store.SetValue(RegistryValueName, BuildStartupCommand(cleanCurrent));
                    return true;
                }
                catch
                {
                    return false;
                }
            }
            return true;
        }
    }
}
