using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ZdnpOfflineClient
{
    internal sealed class MainForm : Form
    {
        private readonly ComboBox requestType = new ComboBox();
        private readonly TextBox applicantName = new TextBox();
        private readonly TextBox applicantId = new TextBox();
        private readonly ComboBox applicantSector = LocationBox();
        private readonly ComboBox applicantWing = LocationBox();
        private readonly TextBox body = new TextBox();
        private readonly ComboBox rightToRequest = AnswerBox();
        private readonly ComboBox reportOrSanction = AnswerBox();
        private readonly ComboBox activeBan = AnswerBox();
        private readonly ComboBox purpose = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        private readonly TextBox itemName = new TextBox { MaxLength = 200, Enabled = false };
        private readonly NumericUpDown itemQuantity = new NumericUpDown { Minimum = 0, Maximum = 1000000, Value = 0, Enabled = false, DecimalPlaces = 0 };
        private bool OneTimeVisit { get { return purpose.SelectedIndex == 0; } }
        private string PurposeValue { get { return purpose.SelectedIndex == 0 ? "one_time_visit" : purpose.SelectedIndex == 1 ? "item_entry" : "other"; } }
        private readonly CheckBox noPreviousVisit = new CheckBox();
        private readonly DateTimePicker lastVisit = new DateTimePicker();
        private readonly Button saveButton = new Button();
        private readonly TextBox username = new TextBox();
        private readonly TextBox accountPassword = new TextBox();
        private readonly TextBox filePassword = new TextBox();
        private readonly Button chooseFilesButton = new Button();
        private readonly Button uploadButton = new Button();
        private readonly Label selectedFilesLabel = new Label();
        private readonly Label statusLabel = new Label();
        private readonly Label backupLabel = new Label();
        internal const string WindowTitle = "ZDNP · е‑Поднесоци офлајн";
        private readonly NotifyIcon tray = new NotifyIcon();
        private readonly Label connectionLabel = new Label { Width = 920, Height = 32, Text = "Известувања: неповрзано" };
        private readonly Button connectButton = new Button { Width = 210, Height = 36, Text = "Поврзи за известувања" };
        private readonly Button disconnectButton = new Button { Width = 180, Height = 36, Text = "Исклучи известувања" };
        private PortalApi notificationApi;
        private string notificationUser;
        private long? notificationCursor;
        private bool notificationBusy, exiting, restoring = true;
        private int connectionGeneration;
        private readonly Timer refreshTimer = new Timer { Interval = 5000 };
        private bool refreshingBackup = false;
        private bool scheduledBackup = false;
        private string lastImportDirectory;
        private string[] selectedFiles = new string[0];

        public MainForm(bool startHidden = false, bool smoke = false)
        {
            Text = WindowTitle;
            StartPosition = FormStartPosition.CenterScreen;
            MinimumSize = new Size(820, 700);
            Size = new Size(1040, 850);
            Font = new Font("Segoe UI", 10F);
            BuildInterface();
            if (smoke) restoring = false;
            tray.Icon = SystemIcons.Application;
            tray.Text = "ZDNP Offline";
            tray.Visible = true;
            var menu = new ContextMenuStrip();
            menu.Items.Add("Отвори ZDNP", null, (s,e) => RestoreWindow());
            var startup = new ToolStripMenuItem("Стартувај со Windows") { CheckOnClick = false };
            startup.Click += (s,e) => {
                try { BackgroundState.SetStartup(!BackgroundState.StartupEnabled()); startup.Checked = BackgroundState.StartupEnabled(); }
                catch { MessageBox.Show("Не може да се смени автоматското стартување."); }
            };
            menu.Opening += (s,e) => { try { startup.Checked = BackgroundState.StartupEnabled(); } catch {} };
            menu.Items.Add(startup);
            menu.Items.Add("Излези целосно", null, (s,e) => { exiting = true; Close(); });
            tray.ContextMenuStrip = menu;
            tray.DoubleClick += (s,e) => RestoreWindow();
            tray.BalloonTipClicked += (s,e) => RestoreWindow();
            FormClosing += (s,e) => {
                if (!exiting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
            };
            Resize += (s,e) => { if (WindowState == FormWindowState.Minimized) Hide(); };
            connectButton.Click += async (s,e) => await ConnectNotifications();
            disconnectButton.Click += (s,e) => DisconnectNotifications();
            Shown += async (sender, args) => {
                if (startHidden) Hide();
                if (smoke) {
                    var smokeTimer = new Timer { Interval = 1000 };
                    bool ready = false;
                    smokeTimer.Tick += (s,e) => {
                        smokeTimer.Stop();
                        if (ready) { smokeTimer.Dispose(); exiting = true; Close(); return; }
                        try {
                            Close();
                            bool hidden = !Visible && !IsDisposed;
                            RestoreWindow();
                            string result = hidden && Visible ? "PASS tray-hide-restore" : "FAIL tray-hide-restore";
                            string path = Environment.GetEnvironmentVariable("ZDNP_SMOKE_RESULT");
                            if (!String.IsNullOrEmpty(path)) File.WriteAllText(path,result);
                        } catch {}
                        ready = true; smokeTimer.Interval = 15000; smokeTimer.Start();
                    };
                    smokeTimer.Start();
                    return;
                }
                if (!smoke) { try { BackgroundState.DefaultStartup(); } catch {} }
                scheduledBackup = await Task.Run(() => BackupStore.RegisterTask());
                await RefreshBackup();
                if (!IsDisposed) { refreshTimer.Start(); if (!smoke) await PollNotifications(); }
            };
            refreshTimer.Tick += async (sender, args) => { await RefreshBackup(); await PollNotifications(); };
            FormClosed += (sender, args) => { refreshTimer.Stop(); refreshTimer.Dispose(); tray.Visible = false; tray.Dispose(); };
        }

        private void RestoreWindow() { Show(); WindowState = FormWindowState.Normal; Activate(); }
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x8000 + 49) { RestoreWindow(); return; }
            if (m.Msg == 0x8000 + 50) { exiting = true; Close(); return; }
            base.WndProc(ref m);
        }
        private void SetNotificationAccount(PortalApi api, Dictionary<string,object> me)
        {
            if (me.ContainsKey("mustChangePassword") && Convert.ToBoolean(me["mustChangePassword"]))
                throw new InvalidOperationException("Прво смени ја почетната лозинка во главната апликација.");
            string id = Convert.ToString(me["id"]);
            if (String.IsNullOrEmpty(id)) throw new InvalidDataException("Невалиден профил.");
            connectionGeneration++;
            notificationApi = api; notificationUser = id;
            notificationCursor = BackgroundState.ReadCursor(id);
            try { BackgroundState.StoreSession(api.SessionId); }
            catch { connectionLabel.Text = "Поврзано само до затворање на програмата."; return; }
            connectionLabel.Text = "Известувања: поврзано · " + Convert.ToString(me["roleLabel"]);
        }
        private void DisconnectNotifications()
        {
            connectionGeneration++; restoring = false; notificationApi = null; notificationUser = null; notificationCursor = null;
            try { BackgroundState.ClearSession(); } catch { connectionLabel.Text = "Не успеа локалното бришење на сесијата."; return; }
            connectionLabel.Text = "Известувања: неповрзано";
        }
        private async Task ConnectNotifications()
        {
            if (notificationBusy || String.IsNullOrWhiteSpace(username.Text) || String.IsNullOrEmpty(accountPassword.Text)) {
                connectionLabel.Text = "Внеси корисничко име и лозинка и обиди се повторно."; return;
            }
            notificationBusy = true; connectButton.Enabled = false;
            int generation = ++connectionGeneration;
            try {
                var api = new PortalApi(); string name = username.Text.Trim(), password = accountPassword.Text;
                var me = await Task.Run(() => { api.Login(name,password); return api.Me(); });
                if (!IsDisposed && generation == connectionGeneration) { restoring = false; SetNotificationAccount(api,me); accountPassword.Clear(); }
            } catch (Exception error) {
                if (!IsDisposed && generation == connectionGeneration) connectionLabel.Text = "Поврзувањето не успеа: " + error.Message;
            } finally { notificationBusy = false; if (!IsDisposed) connectButton.Enabled = true; }
        }
        private async Task PollNotifications()
        {
            if (notificationBusy || IsDisposed) return;
            notificationBusy = true;
            int generation = connectionGeneration;
            try {
                if (notificationApi == null && restoring) {
                    string token = BackgroundState.ReadSession();
                    if (String.IsNullOrEmpty(token)) { restoring = false; return; }
                    var restoredApi = new PortalApi(); restoredApi.RestoreSession(token);
                    var me = await Task.Run(() => restoredApi.Me());
                    if (IsDisposed || generation != connectionGeneration) return;
                    restoring = false; SetNotificationAccount(restoredApi,me); generation = connectionGeneration;
                }
                var api = notificationApi;
                if (api == null) return;
                long? after = notificationCursor;
                var data = await Task.Run(() => api.Notifications(after));
                if (IsDisposed || generation != connectionGeneration) return;
                long cursor = Convert.ToInt64(data["cursor"]);
                string summary = BackgroundState.Summary(data["events"]);
                if (!String.IsNullOrEmpty(summary)) {
                    tray.ShowBalloonTip(5000,"ZDNP Offline",summary,ToolTipIcon.Info);
                }
                notificationCursor = cursor;
                BackgroundState.WriteCursor(notificationUser, cursor);
            } catch (SessionExpiredException) {
                if (!IsDisposed && generation == connectionGeneration) { DisconnectNotifications(); connectionLabel.Text = "Сесијата истече. Најави се повторно."; }
            } catch {
                // The same cursor is retried automatically after connectivity returns.
            } finally { notificationBusy = false; }
        }

        private async Task RefreshBackup()
        {
            if (refreshingBackup || IsDisposed) return;
            refreshingBackup = true;
            try
            {
                string status = await Task.Run(() => BackupStore.RunDue());
                if (!IsDisposed) backupLabel.Text = status + (scheduledBackup ? "" : " · Задачата не е регистрирана; backup само додека апликацијата работи.");
            }
            catch
            {
                if (!IsDisposed) backupLabel.Text = "Backup не успеа. Провери слободен простор и дозволи; ќе се обидам повторно.";
            }
            finally { refreshingBackup = false; }
        }

        private void BuildInterface()
        {
            var tabs = new TabControl { Dock = DockStyle.Fill };
            var offlineTab = new TabPage("Офлајн внес");
            var uploadTab = new TabPage("Испрати датотеки");
            tabs.TabPages.Add(offlineTab);
            tabs.TabPages.Add(uploadTab);
            Controls.Add(tabs);

            var offline = new FlowLayoutPanel {
                Dock = DockStyle.Fill, AutoScroll = true, FlowDirection = FlowDirection.TopDown,
                WrapContents = false, Padding = new Padding(14)
            };
            offlineTab.Controls.Add(offline);
            backupLabel.Width = 920;
            backupLabel.Height = 50;
            backupLabel.Text = "Backup · секој ден во 17:30";
            offline.Controls.Add(backupLabel);
            var refreshButton = new Button { Text = "Освежи", Width = 160, Height = 36 };
            refreshButton.Click += async (s, e) => await RefreshBackup();
            offline.Controls.Add(new Panel { Width = 920, Height = 44, Controls = { refreshButton } });
            offline.Controls.Add(new Label {
                Text = "Работи без интернет. Секоја молба или барање се шифрира пред зачувување на избрана папка или USB.",
                Width = 920, Height = 52, BackColor = Color.FromArgb(255, 243, 214),
                Padding = new Padding(8), TextAlign = ContentAlignment.MiddleLeft
            });

            requestType.DropDownStyle = ComboBoxStyle.DropDownList;
            requestType.Items.AddRange(new object[] { "Молба", "Барање" });
            requestType.SelectedIndex = 0;
            offline.Controls.Add(Row("Вид на поднесок", requestType));
            offline.Controls.Add(Row("Име и презиме на подносителот", applicantName));
            applicantId.KeyPress += OnlyDigits;
            offline.Controls.Add(Row("ID број на подносителот", applicantId));
            BindLocation(applicantSector, applicantWing);
            offline.Controls.Add(Row("Сектор", applicantSector));
            offline.Controls.Add(Row("Крило / одделение", applicantWing));
            offline.Controls.Add(Row("Дали има право на барањето?", rightToRequest));
            offline.Controls.Add(Row("Под извештај или санкција?", reportOrSanction));
            offline.Controls.Add(Row("Има активни забрани?", activeBan));

            purpose.Items.AddRange(new object[] { "Еднократна посета", "Влез на предмет", "Друга намена" });
            purpose.SelectedIndex = -1;
            purpose.SelectedIndexChanged += (sender, e) => {
                noPreviousVisit.Enabled = OneTimeVisit;
                if (!OneTimeVisit) noPreviousVisit.Checked = false;
                lastVisit.Enabled = OneTimeVisit && !noPreviousVisit.Checked;
                itemName.Enabled = itemQuantity.Enabled = purpose.SelectedIndex == 1;
                if (purpose.SelectedIndex != 1) { itemName.Clear(); itemQuantity.Value = 0; }
            };
            offline.Controls.Add(Row("Намена на поднесокот *", purpose));
            offline.Controls.Add(Row("Предмет (за влез на предмет) *", itemName));
            offline.Controls.Add(Row("Количина (цели парчиња) *", itemQuantity));
            noPreviousVisit.Text = "Нема претходна еднократна посета";
            noPreviousVisit.AutoSize = true;
            noPreviousVisit.Enabled = false;
            noPreviousVisit.CheckedChanged += (s, e) => lastVisit.Enabled = OneTimeVisit && !noPreviousVisit.Checked;
            offline.Controls.Add(new Panel { Width = 920, Height = 34, Controls = { noPreviousVisit } });
            lastVisit.Format = DateTimePickerFormat.Short;
            lastVisit.MaxDate = DateTime.Today;
            lastVisit.Enabled = false;
            offline.Controls.Add(Row("Датум на последната посета", lastVisit));

            body.Multiline = true;
            body.ScrollBars = ScrollBars.Vertical;
            body.MaxLength = 6000;
            body.Height = 120;
            offline.Controls.Add(Row("Забелешка / образложение", body, 140));

            saveButton.Text = "Зачувај шифрирана датотека";
            saveButton.Width = 280;
            saveButton.Height = 44;
            saveButton.Click += SaveOffline;
            offline.Controls.Add(new Panel { Width = 920, Height = 54, Controls = { saveButton } });

            var upload = new FlowLayoutPanel {
                Dock = DockStyle.Fill, AutoScroll = true, FlowDirection = FlowDirection.TopDown,
                WrapContents = false, Padding = new Padding(14)
            };
            uploadTab.Controls.Add(upload);
            upload.Controls.Add(new Label {
                Text = "Избери шифрирани .zdnp датотеки од локален диск, USB или папка. Најавата е дозволена за овластени сметки од одделенијата и интерната амбуланта.",
                Width = 920, Height = 58, BackColor = Color.FromArgb(235, 244, 243),
                Padding = new Padding(8), TextAlign = ContentAlignment.MiddleLeft
            });
            chooseFilesButton.Text = "Избери .zdnp датотеки";
            chooseFilesButton.Width = 260;
            chooseFilesButton.Height = 42;
            chooseFilesButton.Click += ChooseFiles;
            upload.Controls.Add(new Panel { Width = 920, Height = 50, Controls = { chooseFilesButton } });
            selectedFilesLabel.Width = 920;
            selectedFilesLabel.Height = 44;
            upload.Controls.Add(selectedFilesLabel);
            upload.Controls.Add(Row("Корисничко име", username));
            accountPassword.UseSystemPasswordChar = true;
            upload.Controls.Add(Row("Лозинка за системската сметка", accountPassword));
            upload.Controls.Add(new FlowLayoutPanel { Width = 920, Height = 44, Controls = { connectButton, disconnectButton } });
            upload.Controls.Add(connectionLabel);
            filePassword.UseSystemPasswordChar = true;
            upload.Controls.Add(Row("Лозинка за шифрираните датотеки", filePassword));
            uploadButton.Text = "Најави се и испрати";
            uploadButton.Width = 260;
            uploadButton.Height = 44;
            uploadButton.Click += UploadFiles;
            upload.Controls.Add(new Panel { Width = 920, Height = 54, Controls = { uploadButton } });
            statusLabel.Width = 920;
            statusLabel.Height = 72;
            statusLabel.Text = "Оригиналните датотеки остануваат на USB. Истата датотека може безбедно да се избере повторно.";
            upload.Controls.Add(statusLabel);
        }

        private static readonly Dictionary<string, string[]> InstitutionSectors = new Dictionary<string, string[]> {
            { "Зграда (затворено)", new[] { "1","2","3","4","5","6","7","8","9","Хашко крило","Изолација","Самици","Амбуланта / старечко","ДН-посети" } },
            { "Полуотворено одделение", new[] { "A1","A2","B1","B2","Самица" } },
            { "Отворено одделение", new[] { "Без крило" } },
            { "Женско одделение", new[] { "Без крило" } }
        };
        private static ComboBox LocationBox() { return new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList }; }
        private static void BindLocation(ComboBox sector, ComboBox wing)
        {
            sector.Items.AddRange(InstitutionSectors.Keys.Cast<object>().ToArray());
            sector.SelectedIndexChanged += (s, e) => {
                wing.Items.Clear();
                if (sector.SelectedItem == null) return;
                wing.Items.AddRange(InstitutionSectors[sector.Text].Cast<object>().ToArray());
                if (wing.Items.Count == 1) wing.SelectedIndex = 0;
            };
        }
        private static bool ValidLocation(string sector, string wing)
        {
            string[] choices;
            return InstitutionSectors.TryGetValue(sector ?? "", out choices) && choices.Contains(wing);
        }
        private bool CompleteLegacyLocation(IDictionary<string, object> record)
        {
            object sectorValue, wingValue;
            record.TryGetValue("applicantSector", out sectorValue);
            record.TryGetValue("applicantWing", out wingValue);
            if (ValidLocation(Convert.ToString(sectorValue), Convert.ToString(wingValue))) return true;
            using (var dialog = new Form { Text = "Усогласи сектор и крило", Width = 540, Height = 265,
                StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
                MaximizeBox = false, MinimizeBox = false })
            {
                var sector = LocationBox();
                var wing = LocationBox();
                BindLocation(sector, wing);
                var label = new Label { Left = 15, Top = 15, Width = 490, Height = 45,
                    Text = "Стара ознака: " + Convert.ToString(wingValue) + ". Избери точна локација за овој поднесок." };
                sector.SetBounds(15, 70, 490, 30);
                wing.SetBounds(15, 110, 490, 30);
                var ok = new Button { Text = "Потврди", Left = 255, Top = 155, Width = 120, Enabled = false, DialogResult = DialogResult.OK };
                var cancel = new Button { Text = "Прескокни", Left = 385, Top = 155, Width = 120, DialogResult = DialogResult.Cancel };
                sector.SelectedIndexChanged += (s, e) => ok.Enabled = ValidLocation(sector.Text, wing.Text);
                wing.SelectedIndexChanged += (s, e) => ok.Enabled = ValidLocation(sector.Text, wing.Text);
                dialog.Controls.AddRange(new Control[] { label, sector, wing, ok, cancel });
                dialog.AcceptButton = ok; dialog.CancelButton = cancel;
                if (dialog.ShowDialog(this) != DialogResult.OK || !ValidLocation(sector.Text, wing.Text)) return false;
                record["applicantSector"] = sector.Text;
                record["applicantWing"] = wing.Text;
                return true;
            }
        }

        private bool CompleteLegacyPurpose(Dictionary<string, object> record)
        {
            if (record.ContainsKey("purpose")) return true; // server validates the explicit payload
            object one;
            if (!record.TryGetValue("oneTimeVisit", out one) || !(one is bool))
                throw new InvalidDataException("Недостасува ознаката за еднократна посета.");
            if ((bool)one)
            {
                record["purpose"] = "one_time_visit"; record["itemName"] = ""; record["itemQuantity"] = null;
                return true;
            }
            using (var dialog = new Form { Text = "Потврди намена на стар поднесок", Width = 560, Height = 400,
                StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
                MaximizeBox = false, MinimizeBox = false })
            {
                var description = new TextBox { Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical,
                    Left = 15, Top = 15, Width = 505, Height = 120,
                    Text = Convert.ToString(record["applicantName"]) + Environment.NewLine + Convert.ToString(record["body"]) };
                var choice = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Left = 15, Top = 145, Width = 505 };
                choice.Items.AddRange(new object[] { "Влез на предмет", "Друга намена" });
                var nameLabel = new Label { Text = "Предмет", Left = 15, Top = 185, Width = 120 };
                var item = new TextBox { Left = 140, Top = 180, Width = 380, MaxLength = 200, Enabled = false };
                var quantityLabel = new Label { Text = "Количина", Left = 15, Top = 225, Width = 120 };
                var quantity = new NumericUpDown { Left = 140, Top = 220, Width = 140, Minimum = 0, Maximum = 1000000, Value = 0, Enabled = false };
                var ok = new Button { Text = "Потврди", Left = 265, Top = 280, Width = 120, Enabled = false, DialogResult = DialogResult.OK };
                var cancel = new Button { Text = "Прескокни", Left = 395, Top = 280, Width = 120, DialogResult = DialogResult.Cancel };
                Action update = () => { item.Enabled = quantity.Enabled = choice.SelectedIndex == 0;
                    ok.Enabled = choice.SelectedIndex == 1 || (choice.SelectedIndex == 0 && !String.IsNullOrWhiteSpace(item.Text) && quantity.Value >= 1); };
                choice.SelectedIndexChanged += (sender, e) => update();
                item.TextChanged += (sender, e) => update();
                quantity.ValueChanged += (sender, e) => update();
                dialog.Controls.AddRange(new Control[] { description, choice, nameLabel, item, quantityLabel, quantity, ok, cancel });
                dialog.AcceptButton = ok; dialog.CancelButton = cancel;
                if (dialog.ShowDialog(this) != DialogResult.OK) return false;
                record["purpose"] = choice.SelectedIndex == 0 ? "item_entry" : "other";
                record["itemName"] = choice.SelectedIndex == 0 ? item.Text.Trim() : "";
                record["itemQuantity"] = choice.SelectedIndex == 0 ? (object)Decimal.ToInt32(quantity.Value) : null;
                return true;
            }
        }

        private static ComboBox AnswerBox()
        {
            var box = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            box.Items.AddRange(new object[] { "Непознато", "Да", "Не" });
            box.SelectedIndex = 0;
            return box;
        }

        private static string AnswerValue(ComboBox box)
        {
            if (box.SelectedIndex == 1) return "yes";
            if (box.SelectedIndex == 2) return "no";
            return "unknown";
        }

        private static Panel Row(string labelText, Control input, int height = 42)
        {
            var panel = new Panel { Width = 920, Height = height };
            panel.Controls.Add(new Label {
                Text = labelText, Left = 0, Top = 8, Width = 270, Height = height - 8,
                TextAlign = ContentAlignment.TopLeft
            });
            input.Left = 280;
            input.Top = 4;
            input.Width = 610;
            if (input is TextBox) ((TextBox)input).Font = new Font("Segoe UI", 10F);
            panel.Controls.Add(input);
            return panel;
        }

        private static void OnlyDigits(object sender, KeyPressEventArgs e)
        {
            if (!Char.IsControl(e.KeyChar) && !Char.IsDigit(e.KeyChar)) e.Handled = true;
        }

        private async void SaveOffline(object sender, EventArgs e)
        {
            if (String.IsNullOrWhiteSpace(applicantName.Text) || applicantName.Text.Trim().Length < 3 ||
                !System.Text.RegularExpressions.Regex.IsMatch(applicantId.Text.Trim(), @"^[0-9]{1,32}$") || !ValidLocation(applicantSector.Text, applicantWing.Text) ||
                String.IsNullOrWhiteSpace(body.Text) || body.Text.Trim().Length < 10)
            {
                MessageBox.Show("Пополнете име, ID број, сектор, крило и образложение од најмалку 10 знаци.", "Недостасуваат податоци",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            if (purpose.SelectedIndex < 0 || (purpose.SelectedIndex == 1 && (String.IsNullOrWhiteSpace(itemName.Text) || itemQuantity.Value < 1)))
            {
                MessageBox.Show("Избери намена. За влез на предмет внеси предмет и количина.", "Недостасува намена",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            if (OneTimeVisit && !noPreviousVisit.Checked && lastVisit.Value.Date > DateTime.Today)
            {
                MessageBox.Show("Датумот на последната посета не може да биде во иднина.", "Невалиден датум",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            string offlineId = OfflineCrypto.NewId();
            using (var dialog = new SaveFileDialog {
                Filter = "ZDNP шифрирана датотека (*.zdnp)|*.zdnp",
                FileName = "ZDNP-" + offlineId + ".zdnp",
                Title = "Избери папка или USB за датотеката",
                AddExtension = true,
                DefaultExt = "zdnp"
            })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                var password = PasswordPrompt.Get("Постави лозинка за датотеката (најмалку 16 знаци).");
                if (password == null) return;
                saveButton.Enabled = false;
                try
                {
                    var record = new Dictionary<string, object> {
                        { "offlineId", offlineId },
                        { "offlineCreatedAt", DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) },
                        { "requestType", requestType.SelectedIndex == 0 ? "molba" : "baranje" },
                        { "purpose", PurposeValue },
                        { "itemName", purpose.SelectedIndex == 1 ? itemName.Text.Trim() : "" },
                        { "itemQuantity", purpose.SelectedIndex == 1 ? (object)Decimal.ToInt32(itemQuantity.Value) : null },
                        { "otherRequestType", "" },
                        { "applicantName", applicantName.Text.Trim() },
                        { "applicantId", applicantId.Text.Trim() },
                        { "applicantSector", applicantSector.Text },
                        { "applicantWing", applicantWing.Text },
                        { "rightToRequest", AnswerValue(rightToRequest) },
                        { "reportOrSanction", AnswerValue(reportOrSanction) },
                        { "activeBan", AnswerValue(activeBan) },
                        { "oneTimeVisit", OneTimeVisit },
                        { "noPreviousOneTimeVisit", OneTimeVisit && noPreviousVisit.Checked },
                        { "lastOneTimeVisit", OneTimeVisit && !noPreviousVisit.Checked
                            ? lastVisit.Value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) : null },
                        { "body", body.Text.Trim() }
                    };
                    byte[] encrypted = await Task.Run(() => OfflineCrypto.Encrypt(record, password));
                    File.WriteAllBytes(dialog.FileName, encrypted);
                    bool copySaved = true;
                    try { await Task.Run(() => BackupStore.Store(offlineId, encrypted)); }
                    catch { copySaved = false; }
                    await RefreshBackup();
                    MessageBox.Show(copySaved
                        ? "Шифрираната датотека е зачувана, со локална копија за дневниот backup. Лозинката е посебна од лозинката за сметката."
                        : "Оригиналната шифрирана датотека е зачувана, но локалната backup копија не успеа. Чувај го оригиналот.",
                        "Зачувано", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    applicantName.Clear(); applicantId.Clear(); applicantSector.SelectedIndex = -1; applicantWing.Items.Clear(); body.Clear();
                    requestType.SelectedIndex = 0;
                    rightToRequest.SelectedIndex = 0; reportOrSanction.SelectedIndex = 0; activeBan.SelectedIndex = 0;
                    purpose.SelectedIndex = -1; itemName.Clear(); itemQuantity.Value = 0; noPreviousVisit.Checked = false; lastVisit.Value = DateTime.Today;
                }
                catch (Exception error)
                {
                    MessageBox.Show("Не успеав да ја зачувам датотеката: " + error.Message,
                        "Грешка", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                finally { saveButton.Enabled = true; }
            }
        }

        private void ChooseFiles(object sender, EventArgs e)
        {
            using (var dialog = new OpenFileDialog {
                InitialDirectory = Directory.Exists(lastImportDirectory) ? lastImportDirectory :
                    Environment.GetFolderPath(Environment.SpecialFolder.MyComputer),
                RestoreDirectory = true,
                CheckFileExists = true,
                CheckPathExists = true,
                Filter = "ZDNP шифрирани датотеки (*.zdnp)|*.zdnp",
                Multiselect = true,
                Title = "Избери шифрирани датотеки од локален диск, USB или папка"
            })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                selectedFiles = dialog.FileNames;
                lastImportDirectory = Path.GetDirectoryName(selectedFiles[0]);
                selectedFilesLabel.Text = "Избрани датотеки: " + selectedFiles.Length + " · " + lastImportDirectory;
            }
        }

        private async void UploadFiles(object sender, EventArgs e)
        {
            if (selectedFiles.Length == 0 || String.IsNullOrWhiteSpace(username.Text) ||
                String.IsNullOrEmpty(accountPassword.Text) || String.IsNullOrEmpty(filePassword.Text))
            {
                MessageBox.Show("Избери датотека и пополни ги двете лозинки и корисничкото име.",
                    "Недостасуваат податоци", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            uploadButton.Enabled = false;
            chooseFilesButton.Enabled = false;
            statusLabel.Text = "Се најавувам и ја проверувам дозволата…";
            int uploaded = 0, duplicate = 0, failed = 0;
            try
            {
                var api = new PortalApi();
                string loginName = username.Text.Trim(), loginPassword = accountPassword.Text, decryptPassword = filePassword.Text;
                await Task.Run(() => api.Login(loginName, loginPassword));
                var me = await Task.Run(() => api.Me());
                string role = Convert.ToString(me.ContainsKey("role") ? me["role"] : "");
                if (!new[] { "closed_unit", "open_unit", "semi_open_unit", "female_unit", "internal_clinic", "social_service", "admission_unit" }.Contains(role))
                    throw new InvalidOperationException("Само овластени корисници од одделенијата и службите можат да испраќаат.");
                if (me.ContainsKey("mustChangePassword") && Convert.ToBoolean(me["mustChangePassword"]))
                    throw new InvalidOperationException("Прво смени ја почетната лозинка во главната апликација, потоа обиди се повторно.");

                if (!notificationBusy && notificationApi == null) { try { restoring = false; SetNotificationAccount(api, me); } catch {} }
                foreach (string path in selectedFiles)
                {
                    try
                    {
                        byte[] bytes = await Task.Run(() => {
                            var file = new FileInfo(path);
                            if (file.Length > 262144) throw new InvalidDataException("Датотеката е преголема.");
                            return File.ReadAllBytes(path);
                        });
                        if (bytes.Length > 262144) throw new InvalidDataException("Датотеката е преголема.");
                        var record = await Task.Run(() => OfflineCrypto.Decrypt(bytes, decryptPassword));
                        try { await Task.Run(() => BackupStore.Store(Convert.ToString(record["offlineId"]), bytes)); }
                        catch { backupLabel.Text = "Локалната backup копија не успеа; оригиналната датотека останува непроменета."; }
                        if (!CompleteLegacyPurpose(record)) throw new InvalidDataException("Намената не е потврдена.");
                        if (!CompleteLegacyLocation(record)) throw new InvalidDataException("Не е избран сектор/крило; датотеката не е испратена.");
                        var response = await Task.Run(() => api.Submit(record));
                        object isDuplicate;
                        if (response.TryGetValue("duplicate", out isDuplicate) && Convert.ToBoolean(isDuplicate))
                            duplicate++;
                        else uploaded++;
                    }
                    catch
                    {
                        failed++;
                    }
                    statusLabel.Text = "Нови: " + uploaded + " · Дупликати: " + duplicate + " · Грешки: " + failed;
                    await Task.Yield();
                }
                MessageBox.Show("Испратени: " + uploaded + Environment.NewLine +
                    "Веќе испратени: " + duplicate + Environment.NewLine +
                    "Грешки: " + failed + Environment.NewLine +
                    "Изворните датотеки останаа на нивната локација.",
                    "Резултат", MessageBoxButtons.OK, MessageBoxIcon.Information);
                accountPassword.Clear();
                filePassword.Clear();
            }
            catch (Exception error)
            {
                statusLabel.Text = "Не успеа: " + error.Message;
                MessageBox.Show(error.Message, "Неуспешно испраќање", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                uploadButton.Enabled = true;
                chooseFilesButton.Enabled = true;
            }
        }
    }

    internal sealed class PasswordPrompt : Form
    {
        private readonly TextBox first = new TextBox { UseSystemPasswordChar = true, Width = 300 };
        private readonly TextBox second = new TextBox { UseSystemPasswordChar = true, Width = 300 };
        public string Password { get; private set; }

        private PasswordPrompt(string instruction)
        {
            Text = "Шифрирање";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            StartPosition = FormStartPosition.CenterParent;
            MinimizeBox = false; MaximizeBox = false; ClientSize = new Size(390, 205);
            var label = new Label { Text = instruction, Left = 16, Top = 12, Width = 355, Height = 45 };
            first.Left = 16; first.Top = 66;
            second.Left = 16; second.Top = 104;
            var ok = new Button { Text = "Продолжи", Left = 230, Top = 151, Width = 140, Height = 34 };
            var cancel = new Button { Text = "Откажи", Left = 80, Top = 151, Width = 140, Height = 34 };
            ok.Click += (s, e) => {
                if (first.Text.Length < 16 || first.Text != second.Text) {
                    MessageBox.Show("Лозинките треба да се совпаднат и да имаат најмалку 16 знаци.");
                    return;
                }
                Password = first.Text;
                DialogResult = DialogResult.OK;
                Close();
            };
            cancel.Click += (s, e) => { DialogResult = DialogResult.Cancel; Close(); };
            Controls.AddRange(new Control[] { label, first, second, ok, cancel });
        }

        public static string Get(string instruction)
        {
            using (var prompt = new PasswordPrompt(instruction))
                return prompt.ShowDialog() == DialogResult.OK ? prompt.Password : null;
        }
    }
}
