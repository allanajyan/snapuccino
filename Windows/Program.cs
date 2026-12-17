using System.Diagnostics;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Snapuccino;

static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new MainWindow());
    }
}

static class Theme
{
    internal static readonly Color Cream = Color.FromArgb(250, 242, 230);
    internal static readonly Color Coffee = Color.FromArgb(67, 40, 28);
    internal static readonly Color Caramel = Color.FromArgb(174, 89, 47);
    internal static Button Button(string text, EventHandler click)
    {
        var b = new Button { Text = text, AutoSize = true, MinimumSize = new Size(120, 38),
            FlatStyle = FlatStyle.Flat, BackColor = Caramel, ForeColor = Color.White,
            Padding = new Padding(8, 2, 8, 2), Margin = new Padding(5) };
        b.FlatAppearance.BorderSize = 0; b.Click += click; return b;
    }
}

sealed class Preferences
{
    public string Folder { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Snapuccino");
    public string Ffmpeg { get; set; } = "ffmpeg.exe";
    public string AudioDevice { get; set; } = "";
    public bool Jpeg { get; set; }
    public bool CopyQuick { get; set; } = true;
    static string FilePath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Snapuccino", "settings.json");
    public static Preferences Read()
    {
        try { return JsonSerializer.Deserialize<Preferences>(File.ReadAllText(FilePath)) ?? new(); }
        catch { return new(); }
    }
    public void Save()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(this));
    }
}

sealed class MainWindow : Form
{
    readonly Preferences prefs = Preferences.Read();
    readonly NotifyIcon tray;
    readonly Label status = new() { AutoSize = true, MaximumSize = new Size(600, 0) };
    readonly ListBox history = new() { Width = 570, Height = 135 };
    readonly TextBox ffmpeg = new() { Width = 395 };
    readonly TextBox audio = new() { Width = 395 };
    readonly CheckBox jpg = new() { Text = "Save screenshots as JPEG", AutoSize = true };
    readonly CheckBox copy = new() { Text = "Copy quick screenshots to clipboard", AutoSize = true };
    Process? recorder;
    
    bool busy, quitting;
    bool hotkeysRegistered;
    const int WM_HOTKEY = 0x0312;
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    public MainWindow()
    {
        Text = "Snapuccino • Windows"; BackColor = Theme.Cream; ForeColor = Theme.Coffee;
        Font = new Font("Segoe UI", 10); MinimumSize = new Size(640, 620); Size = new Size(680, 760);
        StartPosition = FormStartPosition.CenterScreen;
        var layout = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown,
            WrapContents = false, AutoScroll = true, Padding = new Padding(18) };
        var header = new FlowLayoutPanel { AutoSize = true, WrapContents = false };
        using (var stream = typeof(Program).Assembly.GetManifestResourceStream("Snapuccino.Callie.png"))
        {
            if (stream != null)
            {
                using var im = Image.FromStream(stream);
                header.Controls.Add(new PictureBox { Image = new Bitmap(im), Size = new Size(72,72), SizeMode = PictureBoxSizeMode.Zoom });
            }
        }
        var title = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false };
        title.Controls.Add(new Label { Text = "Snapuccino", Font = new Font("Segoe UI", 25, FontStyle.Bold), AutoSize = true });
        title.Controls.Add(new Label { Text = "Capture. Annotate. Sip.  •  Windows preview", AutoSize = true });
        header.Controls.Add(title); layout.Controls.Add(header);
        layout.Controls.Add(new Label { Text = "Capture", Font = new Font("Segoe UI", 15, FontStyle.Bold), AutoSize = true, Margin = new Padding(3,12,3,3) });
        var captures = new FlowLayoutPanel { Width = 590, Height = 100, WrapContents = true };
        captures.Controls.Add(Theme.Button("Area + edit", (_,_) => Capture(1)));
        captures.Controls.Add(Theme.Button("Quick area", (_,_) => Capture(2)));
        captures.Controls.Add(Theme.Button("Screen", (_,_) => Capture(3)));
        captures.Controls.Add(Theme.Button("Window", (_,_) => Capture(4)));
        captures.Controls.Add(Theme.Button("Record area", (_,_) => Capture(5)));
        captures.Controls.Add(Theme.Button("Record screen", (_,_) => Capture(6)));
        captures.Controls.Add(Theme.Button("Stop recording", async (_,_) => await StopRecording()));
        captures.Controls.Add(Theme.Button("Record window", (_,_) => Capture(8)));
        layout.Controls.Add(captures);
        layout.Controls.Add(new Label { Text = "Ctrl + Alt + 1–7: capture, record and stop", AutoSize = true });
        layout.Controls.Add(status);
        layout.Controls.Add(new Label { Text = "Recent captures (double-click to open)", AutoSize = true, Font = new Font("Segoe UI", 11, FontStyle.Bold) });
        history.DoubleClick += (_,_) => { if(history.SelectedItem is string p) OpenPath(p); };
        layout.Controls.Add(history);
        var dirs = new FlowLayoutPanel { AutoSize = true, WrapContents = false };
        dirs.Controls.Add(Theme.Button("Open folder", (_,_) => { try { Directory.CreateDirectory(prefs.Folder); OpenPath(prefs.Folder); } catch(Exception e) { ShowError(e); } }));
        dirs.Controls.Add(Theme.Button("Change folder", (_,_) => { using var d = new FolderBrowserDialog { SelectedPath = prefs.Folder };
            if(d.ShowDialog(this)==DialogResult.OK) { prefs.Folder=d.SelectedPath; SavePrefs(); RefreshHistory(); } }));
        layout.Controls.Add(dirs);
        layout.Controls.Add(new Label { Text = "Settings", Font = new Font("Segoe UI", 15, FontStyle.Bold), AutoSize = true });
        layout.Controls.Add(new Label { Text = "FFmpeg executable (required for recording)", AutoSize = true });
        ffmpeg.Text = prefs.Ffmpeg; layout.Controls.Add(ffmpeg);
        layout.Controls.Add(new Label { Text = "Optional DirectShow audio input name (blank = silent)", AutoSize = true });
        audio.Text = prefs.AudioDevice; layout.Controls.Add(audio);
        jpg.Checked = prefs.Jpeg; copy.Checked = prefs.CopyQuick;
        layout.Controls.Add(jpg); layout.Controls.Add(copy);
        layout.Controls.Add(Theme.Button("Save settings", (_,_) => {
            prefs.Ffmpeg = ffmpeg.Text.Trim(); prefs.AudioDevice = audio.Text.Trim(); prefs.Jpeg = jpg.Checked; prefs.CopyQuick = copy.Checked;
            SavePrefs(); status.Text = "Settings saved."; }));
        var brand = new LinkLabel { Text = "Made by The Geekly Gal", AutoSize = true };
        brand.LinkClicked += (_,_) => OpenPath("https://projects.thegeeklygal.com/");
        layout.Controls.Add(brand);
        var support = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0,0,0,4) };
        support.Controls.Add(new Label { Text = "Enjoying Snapuccino?", AutoSize = true, Font = new Font("Segoe UI",9), ForeColor = Theme.Coffee });
        var coffee = new LinkLabel { Text = "☕ Buy me a coffee", AutoSize = true, Font = new Font("Segoe UI",9), LinkColor = Theme.Caramel, ActiveLinkColor = Theme.Coffee, VisitedLinkColor = Theme.Caramel };
        coffee.LinkClicked += (_,_) => OpenPath("https://buymeacoffee.com/thegeeklygal");
        support.Controls.Add(coffee); layout.Controls.Add(support);
        Controls.Add(layout);
        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Snapuccino", null, (_,_) => { Show(); WindowState = FormWindowState.Normal; Activate(); });
        menu.Items.Add("Capture area", null, (_,_) => Capture(1));
        menu.Items.Add("Quick capture", null, (_,_) => Capture(2));
        menu.Items.Add("Record area", null, (_,_) => Capture(5));
        menu.Items.Add("Stop recording", null, async (_,_) => await StopRecording());
        menu.Items.Add("Quit", null, async (_,_) => { await StopRecording(); if(recorder is { HasExited:false }) return; quitting = true; Close(); });
        tray = new NotifyIcon { Icon = SystemIcons.Application, Text = "Snapuccino", ContextMenuStrip = menu, Visible = true };
        tray.DoubleClick += (_,_) => { Show(); WindowState = FormWindowState.Normal; Activate(); };
        RefreshHistory();
    }
    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        if(hotkeysRegistered) return;
        var missing = new List<int>();
        for(int i=1;i<=7;i++) if(!RegisterHotKey(Handle,i,0x0001|0x0002|0x4000,(uint)(0x30+i))) missing.Add(i);
        hotkeysRegistered = true;
        status.Text = missing.Count==0 ? "Ready to brew a capture." : "Unavailable shortcuts: Ctrl+Alt+" + string.Join(", ",missing);
    }
    protected override void WndProc(ref Message m)
    {
        if(m.Msg==WM_HOTKEY) { var action=m.WParam.ToInt32(); if(action==7) _=StopRecording(); else Capture(action); }
        base.WndProc(ref m);
    }
    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if(!quitting && e.CloseReason==CloseReason.UserClosing) { e.Cancel=true; Hide(); return; }
        for(int i=1;i<=7;i++) UnregisterHotKey(Handle,i);
        tray.Visible=false; tray.Dispose();
        if(recorder is { HasExited:false }) { try { recorder.StandardInput.WriteLine("q"); } catch {} }
        base.OnFormClosing(e);
    }
    void SavePrefs() { try { prefs.Save(); } catch(Exception e) { ShowError(e); } }
    void ShowError(Exception e) { status.Text=e.Message; MessageBox.Show(this,e.Message,"Snapuccino",MessageBoxButtons.OK,MessageBoxIcon.Warning); }
    void OpenPath(string path) { try { Process.Start(new ProcessStartInfo(path){UseShellExecute=true}); } catch(Exception e){ShowError(e);} }
    string NextPath(string extension) { Directory.CreateDirectory(prefs.Folder); return Path.Combine(prefs.Folder,$"Snapuccino-{DateTime.Now:yyyyMMdd-HHmmss-fff}.{extension}"); }
    void RefreshHistory()
    {
        history.Items.Clear();
        try { if(Directory.Exists(prefs.Folder)) foreach(var f in new DirectoryInfo(prefs.Folder).EnumerateFiles()
            .Where(f=>new[]{".png",".jpg",".jpeg",".mp4"}.Contains(f.Extension.ToLowerInvariant())).OrderByDescending(f=>f.LastWriteTime).Take(30))
            history.Items.Add(f.FullName); } catch(Exception e){status.Text=e.Message;}
    }
    async void Capture(int action)
    {
        if(busy || recorder!=null) { status.Text="Finish the current capture first."; return; }
        busy=true; bool visible=Visible;
        try
        {
            Hide(); await Task.Delay(180);
            Rectangle? rect;
            if(action is 3 or 6) rect=Screen.FromPoint(Cursor.Position).Bounds;
            else if(action is 4 or 8)
            {
                using var picker=new WindowPicker();
                rect=picker.ShowDialog()==DialogResult.OK?picker.SelectedBounds:null;
            }
            else
            {
                using var picker=new RegionPicker();
                rect=picker.ShowDialog()==DialogResult.OK?picker.Selection:null;
            }
            if(rect is not Rectangle region || region.Width<2 || region.Height<2) return;
            await Task.Delay(140);
            if(action>=5) { StartRecording(region); return; }
            using var bitmap=new Bitmap(region.Width,region.Height,PixelFormat.Format32bppArgb);
            using(var g=Graphics.FromImage(bitmap)) g.CopyFromScreen(region.Location,Point.Empty,region.Size);
            if(action==1 || action==4 || action==3) { using var editor=new Editor(bitmap,()=>NextPath(prefs.Jpeg?"jpg":"png"),prefs.Jpeg); editor.ShowDialog(); }
            else
            {
                var path=NextPath(prefs.Jpeg?"jpg":"png");
                bitmap.Save(path,prefs.Jpeg?ImageFormat.Jpeg:ImageFormat.Png);
                status.Text="Saved: "+Path.GetFileName(path);
                if(prefs.CopyQuick) Clipboard.SetImage(bitmap);
            }
            RefreshHistory();
        }
        catch(Exception e){ShowError(e);}
        finally { busy=false; if(visible && recorder==null) { Show(); Activate(); } }
    }
    void StartRecording(Rectangle r)
    {
        if(r.Width<2||r.Height<2) return;
        r.Width -= r.Width%2; r.Height -= r.Height%2;
        var path=NextPath("mp4");
        var start=new ProcessStartInfo(string.IsNullOrWhiteSpace(prefs.Ffmpeg)?"ffmpeg.exe":prefs.Ffmpeg) {
            UseShellExecute=false, RedirectStandardInput=true, RedirectStandardError=true, CreateNoWindow=true };
        void Add(params string[] args){foreach(var a in args)start.ArgumentList.Add(a);}
        Add("-hide_banner","-loglevel","error","-y","-f","gdigrab","-framerate","30","-offset_x",r.X.ToString(),"-offset_y",r.Y.ToString(),
            "-video_size",$"{r.Width}x{r.Height}","-draw_mouse","1","-i","desktop");
        if(!string.IsNullOrWhiteSpace(prefs.AudioDevice)) Add("-f","dshow","-i","audio="+prefs.AudioDevice);
        Add("-c:v","libx264","-preset","ultrafast","-pix_fmt","yuv420p");
        if(!string.IsNullOrWhiteSpace(prefs.AudioDevice)) Add("-c:a","aac");
        Add("-movflags","+faststart",path);
        var p=new Process{StartInfo=start,EnableRaisingEvents=true};
        var errors=new System.Text.StringBuilder();
        p.ErrorDataReceived+=(_,e)=>{if(e.Data!=null)lock(errors){if(errors.Length<16000)errors.AppendLine(e.Data);}};
        p.Exited+=(_,_)=>{ if(IsDisposed)return; try{BeginInvoke((Action)(()=>RecordingEnded(p,path,errors)));}catch(InvalidOperationException){} };
        recorder=p;
        try { p.Start(); p.BeginErrorReadLine(); }
        catch { recorder=null; p.Dispose(); throw new InvalidOperationException("Recording could not start. Install FFmpeg and set its executable path in Settings."); }
        status.Text="Recording… Ctrl+Alt+7 to stop."; tray.Text="Snapuccino • Recording"; tray.Icon=SystemIcons.Warning;
    }
    async Task StopRecording()
    {
        var p=recorder;
        if(p==null)return;
        try { if(!p.HasExited) { await p.StandardInput.WriteLineAsync("q"); await p.StandardInput.FlushAsync(); var exited=p.WaitForExitAsync(); await Task.WhenAny(exited,Task.Delay(15000)); if(!p.HasExited){status.Text="FFmpeg has not stopped; wait and retry.";return;} } }
        catch(Exception e){status.Text=e.Message;}
    }
    void RecordingEnded(Process p,string path,System.Text.StringBuilder errors)
    {
        if(recorder!=p)return;
        var exit=p.ExitCode; recorder=null; p.Dispose();
        tray.Text="Snapuccino"; tray.Icon=SystemIcons.Application;
        string detail; lock(errors){detail=errors.ToString().Trim();}
        status.Text=exit==0 && File.Exists(path)?"Saved: "+Path.GetFileName(path):"Recording failed: "+(detail.Length>200?detail[..200]:detail);
        RefreshHistory();
    }
}
