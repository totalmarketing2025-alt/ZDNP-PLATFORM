using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ZdnpOfflineClient
{
    // Session tokens are Windows-user-bound DPAPI ciphertext; no password is saved.
    internal static class BackgroundState
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string PrefKey = @"Software\ZDNP\Offline";
        private const string ValueName = "ZDNPOffline";
        private const string TokenName = "NotificationSession";
        private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("ZDNP-Offline-Notification-v1");
        internal static bool StartupEnabled()
        {
            using (var key = Registry.CurrentUser.OpenSubKey(RunKey)) return key != null && key.GetValue(ValueName) != null;
        }
        internal static void SetStartup(bool enabled)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
            {
                if (enabled) key.SetValue(ValueName, "\"" + Application.ExecutablePath + "\" --background");
                else key.DeleteValue(ValueName, false);
            }
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey)) key.SetValue("StartupConfigured", 1);
        }
        internal static void DefaultStartup()
        {
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey))
                if (key.GetValue("StartupConfigured") != null) return;
            SetStartup(true);
        }
        internal static void StoreSession(string token)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey))
                key.SetValue(TokenName, ProtectedData.Protect(Encoding.UTF8.GetBytes(token), Entropy, DataProtectionScope.CurrentUser), RegistryValueKind.Binary);
        }
        internal static string ReadSession()
        {
            using (var key = Registry.CurrentUser.OpenSubKey(PrefKey))
            {
                var bytes = key == null ? null : key.GetValue(TokenName) as byte[];
                if (bytes == null) return null;
                return Encoding.UTF8.GetString(ProtectedData.Unprotect(bytes, Entropy, DataProtectionScope.CurrentUser));
            }
        }
        internal static void ClearSession()
        {
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey)) key.DeleteValue(TokenName, false);
        }
        internal static long? ReadCursor(string id)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey + @"\NotificationCursors"))
            {
                long value;
                return Int64.TryParse(Convert.ToString(key.GetValue(id)), out value) && value >= 0 ? (long?)value : null;
            }
        }
        internal static void WriteCursor(string id, long value)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(PrefKey + @"\NotificationCursors")) key.SetValue(id, value.ToString(System.Globalization.CultureInfo.InvariantCulture));
        }
        internal static string Summary(object events)
        {
            var labels = new Dictionary<string, string> { {"new_request","нови поднесоци"}, {"approved","одобрени поднесоци"}, {"rejected","одбиени поднесоци"},
                {"forwarded","препратени поднесоци"}, {"realized","реализирани поднесоци"}, {"chat","нови пораки"} };
            var counts = new Dictionary<string, int>();
            var list = events as System.Collections.IEnumerable;
            if (list != null) foreach (object raw in list)
            {
                var item = raw as IDictionary<string, object>;
                if (item == null || !item.ContainsKey("kind")) continue;
                string kind = Convert.ToString(item["kind"]);
                if (!labels.ContainsKey(kind)) continue;
                counts[kind] = counts.ContainsKey(kind) ? counts[kind]+1 : 1;
            }
            var parts = new List<string>();
            foreach (var label in labels) if (counts.ContainsKey(label.Key)) parts.Add(counts[label.Key] + " " + label.Value);
            return String.Join(" · ", parts);
        }
    }
}
