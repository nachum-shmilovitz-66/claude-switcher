using System.Drawing;
using System.Windows.Forms;

namespace ClaudeSwitcher
{
    /// <summary>Asks for an account name.</summary>
    internal sealed class NameDialog : Form
    {
        private readonly TextBox box = new TextBox { Dock = DockStyle.Top, MaxLength = 40 };

        private NameDialog(string title, string text, string button, string value)
        {
            Text = title;
            Font = SystemFonts.MessageBoxFont;
            AutoScaleMode = AutoScaleMode.Font;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MinimizeBox = MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            TopMost = true;
            AutoSize = true;
            AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = new Padding(16);

            var ok = new Button { Text = button, DialogResult = DialogResult.OK, AutoSize = true };
            var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true };
            var buttons = new FlowLayoutPanel
            {
                FlowDirection = FlowDirection.RightToLeft, AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 12, 0, 0),
            };
            buttons.Controls.Add(cancel);
            buttons.Controls.Add(ok);

            var layout = new TableLayoutPanel { ColumnCount = 1, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Dock = DockStyle.Fill };
            layout.Controls.Add(new Label { Text = text, AutoSize = true, MaximumSize = new Size(380, 0), Margin = new Padding(0, 0, 0, 10) });
            layout.Controls.Add(box);
            layout.Controls.Add(buttons);
            Controls.Add(layout);
            AcceptButton = ok;
            CancelButton = cancel;
            box.Text = value;
            box.MinimumSize = new Size(380, 0);
            Shown += (s, e) => { Activate(); box.Focus(); box.SelectAll(); };
        }

        public static string? Ask(string title, string text, string button, string value)
        {
            using (var dialog = new NameDialog(title, text, button, value))
                return dialog.ShowDialog() == DialogResult.OK ? dialog.box.Text : null;
        }
    }
}
