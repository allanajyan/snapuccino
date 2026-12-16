using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace Snapuccino;

sealed class Editor : Form
{
    Bitmap image;
    readonly Stack<Bitmap> undo=new(), redo=new();
    readonly PictureBox canvas=new(){Dock=DockStyle.Fill,SizeMode=PictureBoxSizeMode.Zoom,BackColor=Color.FromArgb(40,31,26)};
    readonly ComboBox tools=new(){DropDownStyle=ComboBoxStyle.DropDownList,Width=120};
    readonly NumericUpDown stroke=new(){Minimum=1,Maximum=40,Value=5,Width=50};
    Color color=Color.OrangeRed; Point first,last; bool drawing;
    readonly Func<string> savePath; readonly bool jpeg;
    public Editor(Bitmap bitmap,Func<string> savePath,bool jpeg)
    {
        this.savePath=savePath;this.jpeg=jpeg;
        image=new Bitmap(bitmap);canvas.Image=image;
        Text="Snapuccino • Annotate"; WindowState=FormWindowState.Maximized;BackColor=Theme.Cream;ForeColor=Theme.Coffee;Font=new Font("Segoe UI",10);
        var bar=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSize=true,Padding=new Padding(7),BackColor=Theme.Cream};
        tools.Items.AddRange(new object[]{"Pen","Arrow","Rectangle","Ellipse","Highlighter","Text","Redact"});tools.SelectedIndex=0;
        bar.Controls.Add(tools);bar.Controls.Add(stroke);
        bar.Controls.Add(Theme.Button("Color",(_,_)=>{using var d=new ColorDialog{Color=color};if(d.ShowDialog(this)==DialogResult.OK)color=d.Color;}));
        bar.Controls.Add(Theme.Button("Undo",(_,_)=>Undo()));bar.Controls.Add(Theme.Button("Redo",(_,_)=>Redo()));
        bar.Controls.Add(Theme.Button("Copy",(_,_)=>{try{Clipboard.SetImage(image);}catch(Exception e){MessageBox.Show(e.Message);} }));
        bar.Controls.Add(Theme.Button("Save",(_,_)=>{try{var p=savePath();image.Save(p,jpeg?ImageFormat.Jpeg:ImageFormat.Png);MessageBox.Show("Saved "+p,"Snapuccino");}catch(Exception e){MessageBox.Show(e.Message);} }));
        canvas.MouseDown+=Down;canvas.MouseMove+=Move;canvas.MouseUp+=Up;canvas.Paint+=Preview;
        Controls.Add(canvas);Controls.Add(bar);
    }
    Rectangle DisplayRect()
    {
        double s=Math.Min((double)canvas.ClientSize.Width/image.Width,(double)canvas.ClientSize.Height/image.Height);
        var w=(int)(image.Width*s);var h=(int)(image.Height*s);
        return new Rectangle((canvas.ClientSize.Width-w)/2,(canvas.ClientSize.Height-h)/2,w,h);
    }
    Point ImagePoint(Point p)
    {
        var r=DisplayRect();
        return new Point(Math.Clamp((int)((p.X-r.X)*(double)image.Width/Math.Max(1,r.Width)),0,image.Width-1),
            Math.Clamp((int)((p.Y-r.Y)*(double)image.Height/Math.Max(1,r.Height)),0,image.Height-1));
    }
    void Snapshot()
    {
        undo.Push(new Bitmap(image));
        if(undo.Count>20){var old=undo.Reverse().ToArray();old[0].Dispose();undo.Clear();foreach(var bmp in old.Skip(1))undo.Push(bmp);}
        while(redo.TryPop(out var b))b.Dispose();
    }
    void Down(object? sender,MouseEventArgs e)
    {
        if(e.Button!=MouseButtons.Left||!DisplayRect().Contains(e.Location))return;
        first=last=ImagePoint(e.Location);Snapshot();drawing=true;canvas.Capture=true;
    }
    void Move(object? sender,MouseEventArgs e)
    {
        if(!drawing)return;var next=ImagePoint(e.Location);
        if(tools.Text is "Pen" or "Highlighter") {using var g=Graphics.FromImage(image);Draw(g,last,next,tools.Text);last=next;}
        else last=next;
        canvas.Invalidate();
    }
    void Up(object? sender,MouseEventArgs e)
    {
        if(!drawing)return;drawing=false;canvas.Capture=false;var end=ImagePoint(e.Location);
        using var g=Graphics.FromImage(image);
        if(tools.Text=="Text")
        {
            using var prompt=new Form{Text="Annotation text",Size=new Size(360,150),StartPosition=FormStartPosition.CenterParent};
            var input=new TextBox{Dock=DockStyle.Top};var ok=new Button{Text="Add",Dock=DockStyle.Bottom,DialogResult=DialogResult.OK};
            prompt.Controls.Add(input);prompt.Controls.Add(ok);prompt.AcceptButton=ok;
            if(prompt.ShowDialog(this)==DialogResult.OK){using var font=new Font(Font.FontFamily,(float)stroke.Value*4,FontStyle.Bold,GraphicsUnit.Pixel);using var b=new SolidBrush(color);g.DrawString(input.Text,font,b,end);}
        }
        else Draw(g,tools.Text is "Pen" or "Highlighter"?last:first,end,tools.Text);
        canvas.Invalidate();
    }
    void Preview(object? sender,PaintEventArgs e)
    {
        if(!drawing || tools.Text is "Pen" or "Highlighter" or "Text")return;
        var r=DisplayRect();if(r.Width<1||r.Height<1)return;
        var state=e.Graphics.Save();e.Graphics.TranslateTransform(r.X,r.Y);e.Graphics.ScaleTransform((float)r.Width/image.Width,(float)r.Height/image.Height);
        Draw(e.Graphics,first,last,tools.Text);e.Graphics.Restore(state);
    }
    void Draw(Graphics g,Point a,Point b,string tool)
    {
        g.SmoothingMode=SmoothingMode.AntiAlias;
        using var p=new Pen(tool=="Highlighter"?Color.FromArgb(85,color):color,(float)stroke.Value*(tool=="Highlighter"?3:1)){StartCap=LineCap.Round,EndCap=LineCap.Round};
        var r=RegionPicker.Normalize(a,b);
        switch(tool)
        {
            case "Arrow": p.EndCap=LineCap.ArrowAnchor;g.DrawLine(p,a,b);break;
            case "Rectangle": g.DrawRectangle(p,r);break;
            case "Ellipse": if(r.Width>0&&r.Height>0)g.DrawEllipse(p,r);break;
            case "Redact": g.FillRectangle(Brushes.Black,r);break;
            default:g.DrawLine(p,a,b);break;
        }
    }
    void Replace(Bitmap next){canvas.Image=null;image.Dispose();image=next;canvas.Image=image;canvas.Invalidate();}
    void Undo(){if(!undo.TryPop(out var prev))return;redo.Push(new Bitmap(image));Replace(prev);}
    void Redo(){if(!redo.TryPop(out var next))return;undo.Push(new Bitmap(image));Replace(next);}
    protected override void Dispose(bool disposing)
    {
        if(disposing){canvas.Image=null;image.Dispose();foreach(var b in undo)b.Dispose();foreach(var b in redo)b.Dispose();}
        base.Dispose(disposing);
    }
}
