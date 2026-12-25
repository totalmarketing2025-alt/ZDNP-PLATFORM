using System;
using System.Collections.Generic;
using System.Configuration;
using System.IO;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using System.Threading;
using System.Runtime.InteropServices;

namespace ZdnpOfflineClient
{
    internal static class Program
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr FindWindow(string className, string windowName);
        [DllImport("user32.dll")]
        private static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr w, IntPtr l);

        [STAThread]
        private static void Main(string[] args)
        {
            if (args.Length == 1 && args[0] == "--self-test")
            {
                try { BackupStore.SelfTest(); }
                catch { Environment.ExitCode = 1; }
                return;
            }
            if (args.Length == 1 && args[0] == "--backup")
            {
                try { BackupStore.RunDue(); }
                catch { Environment.ExitCode = 1; }
                return;
            }
            if (args.Length == 1 && args[0] == "--install-task")
            {
                Environment.ExitCode = BackupStore.RegisterTask() ? 0 : 1;
                return;
            }
            if (args.Length == 1 && args[0] == "--remove-task")
            {
                BackupStore.RemoveTask();
                return;
            }
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            ServicePointManager.Expect100Continue = false;
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool first;
            using (var mutex = new Mutex(false, @"Local\ZDNPOfflineUI", out first))
            {
                if (!first)
                {
                    IntPtr window = FindWindow(null, MainForm.WindowTitle);
                    if (window != IntPtr.Zero) PostMessage(window, 0x8000 + 49, IntPtr.Zero, IntPtr.Zero);
                    return;
                }
                Application.Run(new MainForm(Array.IndexOf(args, "--background") >= 0,
                    Array.IndexOf(args, "--ci-smoke-background") >= 0));
            }
        }
    }

    internal static class OfflineCrypto
    {
        private const int Iterations = 210000;
        private const string Format = "ZDNP-OFFLINE-V1";
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 262144 };

        public static string NewId()
        {
            var bytes = RandomBytes(16);
            var result = new StringBuilder(bytes.Length * 2);
            foreach (byte item in bytes) result.Append(item.ToString("x2"));
            return result.ToString();
        }

        public static byte[] Encrypt(IDictionary<string, object> record, string passphrase)
        {
            byte[] salt = RandomBytes(16), iv = RandomBytes(16);
            byte[] keys = Derive(passphrase, salt);
            byte[] clear = Encoding.UTF8.GetBytes(Json.Serialize(record));
            byte[] cipherText;
            using (var aes = Aes.Create())
            {
                aes.KeySize = 256; aes.BlockSize = 128; aes.Mode = CipherMode.CBC; aes.Padding = PaddingMode.PKCS7;
                aes.Key = Slice(keys, 0, 32); aes.IV = iv;
                using (var transform = aes.CreateEncryptor())
                    cipherText = transform.TransformFinalBlock(clear, 0, clear.Length);
            }
            var envelope = new Dictionary<string, object> {
                { "format", Format }, { "version", 1 }, { "kdf", "PBKDF2-HMAC-SHA256" },
                { "iterations", Iterations }, { "cipher", "AES-256-CBC-PKCS7-HMAC-SHA256" },
                { "salt", Convert.ToBase64String(salt) }, { "iv", Convert.ToBase64String(iv) },
                { "ciphertext", Convert.ToBase64String(cipherText) },
                { "mac", Convert.ToBase64String(ComputeMac(Slice(keys, 32, 32), salt, iv, cipherText)) }
            };
            return Encoding.UTF8.GetBytes(Json.Serialize(envelope));
        }

        public static Dictionary<string, object> Decrypt(byte[] bytes, string passphrase)
        {
            var envelope = Json.Deserialize<Dictionary<string, object>>(Encoding.UTF8.GetString(bytes));
            if (envelope == null || Value(envelope, "format") != Format ||
                Convert.ToInt32(envelope["version"]) != 1 ||
                Value(envelope, "kdf") != "PBKDF2-HMAC-SHA256" ||
                Convert.ToInt32(envelope["iterations"]) != Iterations ||
                Value(envelope, "cipher") != "AES-256-CBC-PKCS7-HMAC-SHA256")
                throw new InvalidDataException("Форматот на датотеката не е поддржан.");

            byte[] salt = Convert.FromBase64String(Value(envelope, "salt"));
            byte[] iv = Convert.FromBase64String(Value(envelope, "iv"));
            byte[] cipherText = Convert.FromBase64String(Value(envelope, "ciphertext"));
            byte[] suppliedMac = Convert.FromBase64String(Value(envelope, "mac"));
            if (salt.Length != 16 || iv.Length != 16 || suppliedMac.Length != 32 ||
                cipherText.Length == 0 || cipherText.Length % 16 != 0)
                throw new InvalidDataException("Датотеката е оштетена.");

            byte[] keys = Derive(passphrase, salt);
            if (!FixedEquals(ComputeMac(Slice(keys, 32, 32), salt, iv, cipherText), suppliedMac))
                throw new InvalidDataException("Лозинката не е точна или датотеката е изменета.");

            byte[] clear;
            using (var aes = Aes.Create())
            {
                aes.KeySize = 256; aes.BlockSize = 128; aes.Mode = CipherMode.CBC; aes.Padding = PaddingMode.PKCS7;
                aes.Key = Slice(keys, 0, 32); aes.IV = iv;
                using (var transform = aes.CreateDecryptor())
                    clear = transform.TransformFinalBlock(cipherText, 0, cipherText.Length);
            }
            var record = Json.Deserialize<Dictionary<string, object>>(Encoding.UTF8.GetString(clear));
            string requestType = Value(record, "requestType");
            if (record == null || (requestType != "molba" && requestType != "baranje") ||
                !System.Text.RegularExpressions.Regex.IsMatch(Value(record, "offlineId"), "^[a-f0-9]{32}$") ||
                String.IsNullOrWhiteSpace(Value(record, "offlineCreatedAt")))
                throw new InvalidDataException("Податоците во датотеката не се валидни.");
            return record;
        }

        private static byte[] Derive(string password, byte[] salt)
        {
            using (var kdf = new Rfc2898DeriveBytes(password, salt, Iterations, HashAlgorithmName.SHA256))
                return kdf.GetBytes(64);
        }

        private static byte[] ComputeMac(byte[] key, byte[] salt, byte[] iv, byte[] cipherText)
        {
            byte[] prefix = Encoding.UTF8.GetBytes(Format);
            byte[] data = new byte[prefix.Length + 1 + salt.Length + iv.Length + cipherText.Length];
            int offset = 0;
            Buffer.BlockCopy(prefix, 0, data, offset, prefix.Length); offset += prefix.Length;
            data[offset++] = 0;
            Buffer.BlockCopy(salt, 0, data, offset, salt.Length); offset += salt.Length;
            Buffer.BlockCopy(iv, 0, data, offset, iv.Length); offset += iv.Length;
            Buffer.BlockCopy(cipherText, 0, data, offset, cipherText.Length);
            using (var hmac = new HMACSHA256(key)) return hmac.ComputeHash(data);
        }

        private static bool FixedEquals(byte[] a, byte[] b)
        {
            if (a.Length != b.Length) return false;
            int diff = 0;
            for (int i = 0; i < a.Length; i++) diff |= a[i] ^ b[i];
            return diff == 0;
        }

        private static byte[] RandomBytes(int count)
        {
            var bytes = new byte[count];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(bytes);
            return bytes;
        }

        private static byte[] Slice(byte[] bytes, int start, int length)
        {
            var result = new byte[length];
            Buffer.BlockCopy(bytes, start, result, 0, length);
            return result;
        }

        private static string Value(IDictionary<string, object> source, string key)
        {
            object value;
            return source != null && source.TryGetValue(key, out value) && value != null
                ? Convert.ToString(value)
                : "";
        }
    }

    internal sealed class ApiResult
    {
        public string Body;
        public string[] Cookies;
    }

    internal sealed class SessionExpiredException : Exception {}

    internal sealed class PortalApi
    {
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 262144 };
        private readonly string baseUrl;
        public string SessionId { get; private set; }

        public PortalApi()
        {
            baseUrl = (ConfigurationManager.AppSettings["ZDNP_API_BASE_URL"] ??
                "https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev").TrimEnd('/');
            if (!baseUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("API адресата мора да користи HTTPS.");
        }

        public void Login(string username, string password)
        {
            ApiResult response = Send("/api/login", "POST", new Dictionary<string, object> {
                { "username", username }, { "password", password }
            }, false);
            foreach (string cookie in response.Cookies)
            {
                var match = System.Text.RegularExpressions.Regex.Match(cookie, @"(?:^|;\s*)sid=([a-f0-9]{64})(?:;|$)");
                if (match.Success) { SessionId = match.Groups[1].Value; return; }
            }
            throw new InvalidOperationException("Серверот не врати валидна сесија.");
        }

        public Dictionary<string, object> Me()
        {
            return Json.Deserialize<Dictionary<string, object>>(Send("/api/me", "GET", null, true).Body);
        }
        public void RestoreSession(string token)
        {
            if (!System.Text.RegularExpressions.Regex.IsMatch(token ?? "", "^[a-f0-9]{64}$")) throw new InvalidDataException("Invalid session");
            SessionId = token;
        }

        public Dictionary<string, object> Notifications(long? after)
        {
            return Json.Deserialize<Dictionary<string, object>>(Send("/api/notifications" +
                (after.HasValue ? "?after=" + after.Value.ToString(System.Globalization.CultureInfo.InvariantCulture) : ""),
                "GET", null, true).Body);
        }


        public Dictionary<string, object> Submit(Dictionary<string, object> record)
        {
            return Json.Deserialize<Dictionary<string, object>>(Send("/api/requests", "POST", record, true).Body);
        }

        private ApiResult Send(string path, string method, object payload, bool authenticated)
        {
            var request = (HttpWebRequest)WebRequest.Create(baseUrl + path);
            request.Method = method;
            request.Accept = "application/json";
            request.Timeout = 30000;
            request.ReadWriteTimeout = 30000;
            request.KeepAlive = false;
            if (authenticated && !String.IsNullOrEmpty(SessionId))
            {
                request.CookieContainer = new CookieContainer();
                request.CookieContainer.Add(new Uri(baseUrl), new Cookie("sid", SessionId));
            }
            if (payload != null)
            {
                byte[] bytes = Encoding.UTF8.GetBytes(Json.Serialize(payload));
                request.ContentType = "application/json";
                request.ContentLength = bytes.Length;
                using (var stream = request.GetRequestStream()) stream.Write(bytes, 0, bytes.Length);
            }
            try
            {
                using (var response = (HttpWebResponse)request.GetResponse())
                using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8))
                    return new ApiResult { Body = reader.ReadToEnd(), Cookies = response.Headers.GetValues("Set-Cookie") ?? new string[0] };
            }
            catch (WebException error)
            {
                var response = error.Response as HttpWebResponse;
                if (response != null)
                {
                    if (response.StatusCode == HttpStatusCode.Unauthorized && authenticated) {
                        response.Dispose();
                        throw new SessionExpiredException();
                    }
                    using (response)
                    using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8))
                    {
                        var data = Json.Deserialize<Dictionary<string, object>>(reader.ReadToEnd());
                        object message;
                        if (data != null && data.TryGetValue("error", out message))
                            throw new InvalidOperationException(Convert.ToString(message));
                    }
                }
                throw new InvalidOperationException("Не можам да се поврзам со системот. Провери интернет и обиди се повторно.");
            }
        }
    }
}
