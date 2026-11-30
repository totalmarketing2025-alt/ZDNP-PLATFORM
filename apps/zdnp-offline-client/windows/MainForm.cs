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
        private readonly TextBox applicantWing = new TextBox();
        private readonly TextBox body = new TextBox();
        private readonly ComboBox rightToRequest = AnswerBox();
        private readonly ComboBox reportOrSanction = AnswerBox();
        private readonly ComboBox activeBan = AnswerBox();
        private readonly CheckBox oneTimeVisit = new CheckBox();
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
        private string[] selectedFiles = new string[0];

        public MainForm()
        {
            Text = "ZDNP · е‑Поднесоци офлајн";
            StartPosition = FormStartPosition.CenterScreen;
            MinimumSize = new Size(820, 700);
            Size = new Size(1040, 850);
            Font = new Font("Segoe UI", 10F);
            BuildInterface();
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
            offline.Controls.Add(Row("Крило / одделение", applicantWing));
            offline.Controls.Add(Row("Дали има право на барањето?", rightToRequest));
            offline.Controls.Add(Row("Под извештај или санкција?", reportOrSanction));
            offline.Controls.Add(Row("Има активни забрани?", activeBan));

            oneTimeVisit.Text = "Поднесокот е за еднократна посета";
            oneTimeVisit.AutoSize = true;
            oneTimeVisit.CheckedChanged += (s, e) => {
                noPreviousVisit.Enabled = oneTimeVisit.Checked;
                lastVisit.Enabled = oneTimeVisit.Checked && !noPreviousVisit.Checked;
            };
            offline.Controls.Add(new Panel { Width = 920, Height = 38, Controls = { oneTimeVisit } });
            noPreviousVisit.Text = "Нема претходна еднократна посета";
            noPreviousVisit.AutoSize = true;
            noPreviousVisit.Enabled = false;
            noPreviousVisit.CheckedChanged += (s, e) => lastVisit.Enabled = oneTimeVisit.Checked && !noPreviousVisit.Checked;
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
                Text = "Избери шифрирани .zdnp датотеки од USB. Најавата е дозволена само за сметки од затворено, отворено и полуотворено одделение.",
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
                String.IsNullOrWhiteSpace(applicantId.Text) || String.IsNullOrWhiteSpace(applicantWing.Text) ||
                String.IsNullOrWhiteSpace(body.Text) || body.Text.Trim().Length < 10)
            {
                MessageBox.Show("Пополнете име, ID број, крило и образложение од најмалку 10 знаци.", "Недостасуваат податоци",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            if (oneTimeVisit.Checked && !noPreviousVisit.Checked && lastVisit.Value.Date > DateTime.Today)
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
                        { "otherRequestType", "" },
                        { "applicantName", applicantName.Text.Trim() },
                        { "applicantId", applicantId.Text.Trim() },
                        { "applicantWing", applicantWing.Text.Trim() },
                        { "rightToRequest", AnswerValue(rightToRequest) },
                        { "reportOrSanction", AnswerValue(reportOrSanction) },
                        { "activeBan", AnswerValue(activeBan) },
                        { "oneTimeVisit", oneTimeVisit.Checked },
                        { "noPreviousOneTimeVisit", oneTimeVisit.Checked && noPreviousVisit.Checked },
                        { "lastOneTimeVisit", oneTimeVisit.Checked && !noPreviousVisit.Checked
                            ? lastVisit.Value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) : null },
                        { "body", body.Text.Trim() }
                    };
                    byte[] encrypted = await Task.Run(() => OfflineCrypto.Encrypt(record, password));
                    File.WriteAllBytes(dialog.FileName, encrypted);
                    MessageBox.Show("Шифрираната датотека е зачувана. Лозинката е посебна од лозинката за сметката.",
                        "Зачувано", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    applicantName.Clear(); applicantId.Clear(); applicantWing.Clear(); body.Clear();
                    requestType.SelectedIndex = 0;
                    rightToRequest.SelectedIndex = 0; reportOrSanction.SelectedIndex = 0; activeBan.SelectedIndex = 0;
                    oneTimeVisit.Checked = false; noPreviousVisit.Checked = false; lastVisit.Value = DateTime.Today;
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
                Filter = "ZDNP шифрирани датотеки (*.zdnp)|*.zdnp",
                Multiselect = true,
                Title = "Избери шифрирани датотеки од USB"
            })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                selectedFiles = dialog.FileNames;
                selectedFilesLabel.Text = "Избрани датотеки: " + selectedFiles.Length;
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
                await Task.Run(() => api.Login(username.Text.Trim(), accountPassword.Text));
                var me = await Task.Run(() => api.Me());
                string role = Convert.ToString(me.ContainsKey("role") ? me["role"] : "");
                if (!new[] { "closed_unit", "open_unit", "semi_open_unit", "female_unit", "internal_clinic" }.Contains(role))
                    throw new InvalidOperationException("Само корисници од затворено, отворено, полуотворено, женско одделение и интерна амбуланта можат да испраќаат.");
                if (me.ContainsKey("mustChangePassword") && Convert.ToBoolean(me["mustChangePassword"]))
                    throw new InvalidOperationException("Прво смени ја почетната лозинка во главната апликација, потоа обиди се повторно.");

                foreach (string path in selectedFiles)
                {
                    try
                    {
                        byte[] bytes = await Task.Run(() => File.ReadAllBytes(path));
                        if (bytes.Length > 262144) throw new InvalidDataException("Датотеката е преголема.");
                        var record = await Task.Run(() => OfflineCrypto.Decrypt(bytes, filePassword.Text));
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
