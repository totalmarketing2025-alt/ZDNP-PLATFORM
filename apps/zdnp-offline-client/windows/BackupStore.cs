using System;
using System.Globalization;
using System.IO;
using System.Security.Principal;
using System.Threading;

namespace ZdnpOfflineClient
{
    // Only encrypted application-managed copies are stored here. Never scan,
    // delete or alter originals on removable drives or arbitrary local disks.
    internal static class BackupStore
    {
        internal static readonly string Root = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "ZDNP", "Offline");
        private static string Records { get { return Path.Combine(Root, "records"); } }
        internal static string Backups { get { return Path.Combine(Root, "backups"); } }
        private static readonly string UserSid = WindowsIdentity.GetCurrent().User.Value;
        private static string TaskName { get { return "ZDNP Offline Backup " + UserSid; } }
        private const int SnapshotRetentionDays = 30;

        private static T Locked<T>(Func<T> work)
        {
            using (var mutex = new Mutex(false, @"Local\ZDNP-Offline-Backup-" + UserSid))
            {
                bool obtained = false;
                try
                {
                    try { obtained = mutex.WaitOne(TimeSpan.FromSeconds(10)); }
                    catch (AbandonedMutexException) { obtained = true; }
                    if (!obtained) throw new IOException("Backup е зафатен; обиди се повторно.");
                    return work();
                }
                finally { if (obtained) mutex.ReleaseMutex(); }
            }
        }

        internal static void Store(string id, byte[] encrypted)
        {
            if (!System.Text.RegularExpressions.Regex.IsMatch(id ?? "", "^[a-f0-9]{32}$"))
                throw new InvalidDataException("Невалиден идентификатор.");
            Locked(() => {
                Directory.CreateDirectory(Records);
                string path = Path.Combine(Records, id + ".zdnp");
                if (File.Exists(path)) return true;
                string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
                try
                {
                    File.WriteAllBytes(temporary, encrypted);
                    File.Move(temporary, path);
                }
                finally { if (File.Exists(temporary)) File.Delete(temporary); }
                return true;
            });
        }

        // Pure scheduling calculation, also used by the installer smoke test.
        internal static DateTime DueDay(DateTime localNow)
        {
            return localNow.TimeOfDay >= new TimeSpan(17, 30, 0) ? localNow.Date : localNow.Date.AddDays(-1);
        }

        internal static string RunDue()
        {
            return Locked(() => RunDueCore(Records, Backups, DateTime.Now));
        }

        private static string RunDueCore(string records, string backups, DateTime now)
        {
                Directory.CreateDirectory(records);
                Directory.CreateDirectory(backups);
                // Preserve every encrypted record indefinitely. Recover managed
                // copies still available in legacy dated snapshots before pruning.
                var datedSnapshots = System.Linq.Enumerable.OrderByDescending(Directory.GetDirectories(backups), folder => folder);
                foreach (string folder in datedSnapshots)
                {
                    DateTime snapshotDay;
                    if (!DateTime.TryParseExact(Path.GetFileName(folder), "yyyy-MM-dd",
                        CultureInfo.InvariantCulture, DateTimeStyles.None, out snapshotDay)) continue;
                    foreach (string file in Directory.GetFiles(folder, "*.zdnp"))
                    {
                        string name = Path.GetFileName(file);
                        if (!System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileNameWithoutExtension(name), "^[a-f0-9]{32}$")) continue;
                        string target = Path.Combine(records, name);
                        if (File.Exists(target)) continue;
                        string tempCopy = target + "." + Guid.NewGuid().ToString("N") + ".tmp";
                        try { File.Copy(file, tempCopy); File.Move(tempCopy, target); }
                        finally { if (File.Exists(tempCopy)) File.Delete(tempCopy); }
                    }
                }

                string day = DueDay(now).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                string destination = Path.Combine(backups, day);
                if (!Directory.Exists(destination))
                {
                    string temporary = Path.Combine(backups, ".pending-" + Guid.NewGuid().ToString("N"));
                    Directory.CreateDirectory(temporary);
                    try
                    {
                        foreach (string file in Directory.GetFiles(records, "*.zdnp"))
                            File.Copy(file, Path.Combine(temporary, Path.GetFileName(file)));
                        // The actual completion time is distinct from the planned day
                        // in case the PC was off at 17:30.
                        File.WriteAllText(Path.Combine(temporary, "completed-utc.txt"),
                            DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture));
                        Directory.Move(temporary, destination);
                    }
                    finally { if (Directory.Exists(temporary)) Directory.Delete(temporary, true); }
                }

                foreach (string folder in Directory.GetDirectories(backups))
                {
                    DateTime date;
                    if (DateTime.TryParseExact(Path.GetFileName(folder), "yyyy-MM-dd",
                        CultureInfo.InvariantCulture, DateTimeStyles.None, out date)
                        && date.Date < now.Date.AddDays(-SnapshotRetentionDays))
                        Directory.Delete(folder, true);
                }
                int count = Directory.GetFiles(records, "*.zdnp").Length;
                string completed = File.ReadAllText(Path.Combine(destination, "completed-utc.txt"));
                DateTime completion = DateTime.Parse(completed, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind).ToLocalTime();
                return "Backup: " + day + " · извршен " + completion.ToString("dd.MM.yyyy HH:mm") + " · локални датотеки: " + count;
        }

        internal static void SelfTest()
        {
            string temp = Path.Combine(Path.GetTempPath(), "zdnp-backup-test-" + Guid.NewGuid().ToString("N"));
            string records = Path.Combine(temp, "records"), backups = Path.Combine(temp, "backups");
            DateTime now = new DateTime(2026, 12, 24, 17, 30, 0, DateTimeKind.Local);
            try
            {
                Directory.CreateDirectory(records);
                if (DueDay(now.AddSeconds(-1)) != now.Date.AddDays(-1) || DueDay(now) != now.Date)
                    throw new InvalidOperationException("Daily schedule mismatch");
                string fresh = Path.Combine(records, "0123456789abcdef0123456789abcdef.zdnp");
                string expired = Path.Combine(records, "abcdef0123456789abcdef0123456789.zdnp");
                var payload = new byte[] {1, 2, 3, 4};
                File.WriteAllBytes(fresh, payload);
                File.SetLastWriteTimeUtc(fresh, now.ToUniversalTime().AddDays(-29));
                File.WriteAllBytes(expired, payload);
                File.SetLastWriteTimeUtc(expired, now.ToUniversalTime().AddDays(-31));
                string oldBackup = Path.Combine(backups, "2026-10-01");
                Directory.CreateDirectory(oldBackup);
                string recoveredName = "11111111111111111111111111111111.zdnp";
                File.WriteAllBytes(Path.Combine(oldBackup, recoveredName), payload);
                RunDueCore(records, backups, now);
                string saved = Path.Combine(backups, "2026-12-24", Path.GetFileName(fresh));
                if (!File.Exists(saved) || !File.Exists(expired) || Directory.Exists(oldBackup)
                    || !File.Exists(Path.Combine(records, recoveredName))
                    || !File.Exists(Path.Combine(backups, "2026-12-24", Path.GetFileName(expired)))
                    || !File.Exists(Path.Combine(backups, "2026-12-24", recoveredName))
                    || !System.Linq.Enumerable.SequenceEqual(File.ReadAllBytes(saved), payload))
                    throw new InvalidOperationException("Backup retention or copy check failed");
                RunDueCore(records, backups, now.AddMinutes(1));
                if (Directory.GetDirectories(backups).Length != 1)
                    throw new InvalidOperationException("Duplicate daily backup");
            }
            finally { if (Directory.Exists(temp)) Directory.Delete(temp, true); }
        }

        // Per-user task, no elevation or stored Windows password. Runs while
        // the user is signed in (including with the application closed). The
        // app catches up on startup after a shutdown or missed trigger.
        internal static bool RegisterTask()
        {
            try
            {
                dynamic scheduler = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service"));
                scheduler.Connect();
                dynamic folder = scheduler.GetFolder("\\");
                dynamic definition = scheduler.NewTask(0);
                definition.RegistrationInfo.Description = "ZDNP encrypted offline backup (17:30 local time)";
                definition.Principal.UserId = WindowsIdentity.GetCurrent().Name;
                definition.Principal.LogonType = 3; // TASK_LOGON_INTERACTIVE_TOKEN
                definition.Settings.Enabled = true;
                definition.Settings.StartWhenAvailable = true;
                definition.Settings.DisallowStartIfOnBatteries = false;
                definition.Settings.StopIfGoingOnBatteries = false;
                definition.Settings.ExecutionTimeLimit = "PT10M";
                dynamic trigger = definition.Triggers.Create(2); // daily
                trigger.StartBoundary = DateTime.Today.AddHours(17).AddMinutes(30).ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
                trigger.DaysInterval = 1;
                trigger.Enabled = true;
                dynamic action = definition.Actions.Create(0);
                action.Path = System.Windows.Forms.Application.ExecutablePath;
                action.Arguments = "--backup";
                folder.RegisterTaskDefinition(TaskName, definition, 6, WindowsIdentity.GetCurrent().Name, null, 3, null);
                return true;
            }
            catch { return false; }
        }

        internal static void RemoveTask()
        {
            try
            {
                dynamic scheduler = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service"));
                scheduler.Connect();
                scheduler.GetFolder("\\").DeleteTask(TaskName, 0);
            }
            catch { }
        }
    }
}
