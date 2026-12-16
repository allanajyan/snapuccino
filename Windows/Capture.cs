using System.Runtime.InteropServices;
using System.Text;

namespace Snapuccino;

sealed class RegionPicker : Form
{
    Point start, end; bool dragging;
    public Rectangle Selection { get; private set; }
    public RegionPicker()
    {
        FormBorderStyle=FormBorderStyle.None; StartPosition=FormStartPosition.Manual;
        AutoScaleMode=AutoScaleMode.None; Bounds=SystemInformation.VirtualScreen; TopMost=true;
        ShowInTaskbar=false; BackColor=Color.Black; Opacity=.32; DoubleBuffered=true;
        KeyPreview=true; Cursor=Cursors.Cross;
        KeyDown+=(_,e)=>{if(e.KeyCode==Keys.Escape){DialogResult=DialogResult.Cancel;Close();}};
        MouseDown+=(_,e)=>{if(e.Button==MouseButtons.Left){start=end=e.Location;dragging=true;Capture=true;Invalidate();}};
        MouseMove+=(_,e)=>{if(dragging){end=e.Location;Invalidate();}};
        MouseUp+=(_,e)=>{
            if(!dragging)return; dragging=false; Capture=false; end=e.Location;
            var r=Normalize(start,end);
            if(r.Width<2||r.Height<2){Invalidate();return;}
            Selection=new Rectangle(PointToScreen(r.Location),r.Size);DialogResult=DialogResult.OK;Close();
        };
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var brush=new SolidBrush(Color.White);
        if(!dragging) { using var hintFont=new Font("Segoe UI",18); e.Graphics.DrawString("Drag to select • Esc to cancel",hintFont,brush,16,16);return; }
        var r=Normalize(start,end);
        using var pen=new Pen(Color.Orange,4);
        e.Graphics.DrawRectangle(pen,r);
        using var font=new Font("Segoe UI",16,FontStyle.Bold);
        e.Graphics.DrawString($"{r.Width} × {r.Height}",font,brush,Math.Max(0,r.X),Math.Max(0,r.Y-29));
    }
    internal static Rectangle Normalize(Point a,Point b)=>Rectangle.FromLTRB(Math.Min(a.X,b.X),Math.Min(a.Y,b.Y),Math.Max(a.X,b.X),Math.Max(a.Y,b.Y));
}

sealed class WindowPicker : Form
{
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int Left,Top,Right,Bottom; }
    delegate bool EnumProc(IntPtr h,IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb,IntPtr p);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder text,int count);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Rect r);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h,int attr,out Rect r,int size);
    sealed record Choice(IntPtr Handle,string Title){ public override string ToString()=>Title; }
    readonly ListBox list=new(){Dock=DockStyle.Fill};
    public Rectangle SelectionBounds {get;private set;}
    public Rectangle SelectedBounds=>SelectionBounds;
    public WindowPicker()
    {
        Text="Select a visible window"; Size=new Size(500,400); StartPosition=FormStartPosition.CenterScreen;
        BackColor=Theme.Cream; ForeColor=Theme.Coffee; Font=new Font("Segoe UI",10);
        EnumWindows((h,_)=>{
            if(!IsWindowVisible(h)||IsIconic(h))return true;
            GetWindowThreadProcessId(h,out uint pid); if(pid==(uint)Environment.ProcessId)return true;
            var s=new StringBuilder(512);GetWindowText(h,s,s.Capacity);
            if(s.Length>0)list.Items.Add(new Choice(h,s.ToString())); return true;
        },IntPtr.Zero);
        var btn=Theme.Button("Capture selected window",(_,_)=>SelectWindow());btn.Dock=DockStyle.Bottom;
        list.DoubleClick+=(_,_)=>SelectWindow();
        Controls.Add(list);Controls.Add(btn);
        if(list.Items.Count>0)list.SelectedIndex=0;
        KeyPreview=true;KeyDown+=(_,e)=>{if(e.KeyCode==Keys.Escape){DialogResult=DialogResult.Cancel;Close();}};
    }
    void SelectWindow()
    {
        if(list.SelectedItem is not Choice c)return;
        Rect r;
        if(DwmGetWindowAttribute(c.Handle,9,out r,Marshal.SizeOf<Rect>())!=0 && !GetWindowRect(c.Handle,out r))return;
        SelectionBounds=Rectangle.Intersect(Rectangle.FromLTRB(r.Left,r.Top,r.Right,r.Bottom),SystemInformation.VirtualScreen);
        if(SelectionBounds.IsEmpty)return;
        Hide();SetForegroundWindow(c.Handle); DialogResult=DialogResult.OK;Close();
    }
}
