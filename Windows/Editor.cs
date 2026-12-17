using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace Snapuccino;

sealed class Editor : Form
{
    sealed record Mark(Guid Id,string Tool,PointF[] Points,Color Color,float Width,string Text);
    sealed class Surface : Panel
    {
        public Surface(){DoubleBuffered=true; ResizeRedraw=true; TabStop=true;}
    }
    readonly Bitmap original;
    readonly List<Mark> marks=new();
    readonly List<Mark[]> undo=new(),redo=new();
    readonly Surface canvas=new(){Dock=DockStyle.Fill,BackColor=Color.FromArgb(40,31,26)};
    readonly ComboBox tools=new(){DropDownStyle=ComboBoxStyle.DropDownList,Width=120};
    readonly NumericUpDown stroke=new(){Minimum=1,Maximum=40,Value=5,Width=55};
    readonly Button edit,trash,undoButton,redoButton,colorButton;
    readonly Label hint=new(){AutoSize=true,Padding=new Padding(3,10,3,3)};
    readonly ToolTip tips=new();
    readonly Func<string> savePath;
    readonly bool jpeg;
    Color color=Color.OrangeRed;
    Guid? selected;
    Mark? pending,dragOriginal;
    Mark[]? dragBefore;
    PointF start;
    bool drawing,resizing,syncing;
    Mark? Selected=>marks.FirstOrDefault(m=>m.Id==selected);
    string Tool=>tools.SelectedItem?.ToString()??"Select";

    public Editor(Bitmap bitmap,Func<string> savePath,bool jpeg)
    {
        this.savePath=savePath;this.jpeg=jpeg;original=new Bitmap(bitmap);
        Text="Snapuccino • Annotate"; WindowState=FormWindowState.Maximized;
        BackColor=Theme.Cream;ForeColor=Theme.Coffee;Font=new Font("Segoe UI",10);
        var bar=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSize=true,Padding=new Padding(7),BackColor=Theme.Cream};
        tools.Items.AddRange(new object[]{"Select","Arrow","Rectangle","Ellipse","Pen","Highlighter","Text","Number","Redact","Solid"});
        tools.SelectedIndex=0;
        tools.SelectedIndexChanged+=(_,_)=>{if(!syncing&&Tool!="Select"){selected=null;Sync();}canvas.Invalidate();};
        stroke.ValueChanged+=(_,_)=>{
            if(syncing)return;var m=Selected;if(m!=null&&m.Width!=(float)stroke.Value){Remember();Replace(m with{Width=(float)stroke.Value});}
            canvas.Invalidate();
        };
        colorButton=Theme.Button("Color",(_,_)=>{
            using var d=new ColorDialog{Color=Selected?.Color??color};
            if(d.ShowDialog(this)!=DialogResult.OK)return;
            color=d.Color;
            if(Selected is Mark m&&m.Color!=color){Remember();Replace(m with{Color=color});}
            canvas.Invalidate();
        });
        edit=Theme.Button("Edit text",(_,_)=>EditSelected());
        trash=new Button{Text="\uE74D",Font=new Font("Segoe MDL2 Assets",15),ForeColor=Color.Firebrick,BackColor=Theme.Cream,
            FlatStyle=FlatStyle.Flat,Size=new Size(42,38),Margin=new Padding(5),AccessibleName="Delete selected annotation",UseVisualStyleBackColor=false};
        trash.FlatAppearance.BorderSize=1;trash.FlatAppearance.BorderColor=Color.Firebrick;trash.Click+=(_,_)=>DeleteSelected();
        tips.SetToolTip(trash,"Delete selected annotation (Delete)");
        undoButton=Theme.Button("Undo",(_,_)=>Undo());redoButton=Theme.Button("Redo",(_,_)=>Redo());
        bar.Controls.AddRange(new Control[]{tools,stroke,colorButton,edit,trash,undoButton,redoButton});
        bar.Controls.Add(Theme.Button("Copy",(_,_)=>{try{using var result=Flatten();Clipboard.SetImage(result);}catch(Exception ex){MessageBox.Show(ex.Message);}}));
        bar.Controls.Add(Theme.Button("Save screenshot…",(_,_)=>Save()));
        bar.Controls.Add(hint);
        canvas.MouseDown+=Down;canvas.MouseMove+=OnCanvasMove;canvas.MouseUp+=Up;canvas.Paint+=PaintCanvas;
        Controls.Add(canvas);Controls.Add(bar);
        Sync();
    }
    void Sync()
    {
        syncing=true;
        try
        {
            var m=Selected;
            if(m!=null){tools.SelectedItem="Select";stroke.Value=Math.Clamp((decimal)m.Width,stroke.Minimum,stroke.Maximum);color=m.Color;}
            edit.Enabled=m?.Tool is "Text" or "Number";
            trash.Enabled=m!=null;
            colorButton.Enabled=m?.Tool is not ("Redact" or "Solid");
            undoButton.Enabled=undo.Count>0;redoButton.Enabled=redo.Count>0;
            hint.Text=m!=null?$"Selected: {m.Tool} • Drag to move, corner to resize":
               Tool=="Text"?"Click the screenshot and type your text.":Tool=="Redact"?"Visual blur only; use Solid for private information.":"Select a mark or choose a drawing tool.";
        }
        finally{syncing=false;}
        canvas.Invalidate();
    }
    void Remember(Mark[]? before=null){undo.Add(before??marks.ToArray());if(undo.Count>50)undo.RemoveAt(0);redo.Clear();}
    void Replace(Mark m){int i=marks.FindIndex(x=>x.Id==m.Id);if(i>=0)marks[i]=m;}
    void Restore(Mark[] state){marks.Clear();marks.AddRange(state);if(Selected==null)selected=null;Sync();}
    void Undo(){if(undo.Count==0)return;redo.Add(marks.ToArray());var s=undo[^1];undo.RemoveAt(undo.Count-1);Restore(s);}
    void Redo(){if(redo.Count==0)return;undo.Add(marks.ToArray());var s=redo[^1];redo.RemoveAt(redo.Count-1);Restore(s);}
    void DeleteSelected(){if(Selected is not Mark m)return;Remember();marks.RemoveAll(x=>x.Id==m.Id);selected=null;Sync();}
    void EditSelected()
    {
        if(Selected is not Mark m || m.Tool is not ("Text" or "Number"))return;
        var value=AskText(m.Text);
        if(value!=null&&value!=m.Text){Remember();Replace(m with{Text=value});Sync();}
    }
    string? AskText(string value)
    {
        using var prompt=new Form{Text="Edit annotation",Size=new Size(400,155),StartPosition=FormStartPosition.CenterParent,
            FormBorderStyle=FormBorderStyle.FixedDialog,MinimizeBox=false,MaximizeBox=false};
        var input=new TextBox{Dock=DockStyle.Top,Text=value,PlaceholderText="Type your annotation"};
        var buttons=new FlowLayoutPanel{Dock=DockStyle.Bottom,Height=48,FlowDirection=FlowDirection.RightToLeft};
        var ok=new Button{Text="Apply",DialogResult=DialogResult.OK,AutoSize=true};
        var cancel=new Button{Text="Cancel",DialogResult=DialogResult.Cancel,AutoSize=true};
        buttons.Controls.Add(ok);buttons.Controls.Add(cancel);prompt.Controls.Add(input);prompt.Controls.Add(buttons);
        prompt.AcceptButton=ok;prompt.CancelButton=cancel;
        prompt.Shown+=(_,_)=>{input.Focus();input.SelectAll();};
        return prompt.ShowDialog(this)==DialogResult.OK&&!string.IsNullOrWhiteSpace(input.Text)?input.Text:null;
    }
    protected override bool ProcessCmdKey(ref Message msg,Keys keys)
    {
        if(keys==Keys.Delete&&Selected!=null){DeleteSelected();return true;}
        if(keys==(Keys.Control|Keys.Z)){Undo();return true;}
        if(keys==(Keys.Control|Keys.Y)||keys==(Keys.Control|Keys.Shift|Keys.Z)){Redo();return true;}
        return base.ProcessCmdKey(ref msg,keys);
    }
    Rectangle DisplayRect()
    {
        double s=Math.Min((double)canvas.ClientSize.Width/original.Width,(double)canvas.ClientSize.Height/original.Height);
        int w=Math.Max(1,(int)(original.Width*s)),h=Math.Max(1,(int)(original.Height*s));
        return new Rectangle((canvas.ClientSize.Width-w)/2,(canvas.ClientSize.Height-h)/2,w,h);
    }
    float Scale=>Math.Max(.001f,(float)DisplayRect().Width/original.Width);
    PointF ImagePoint(Point p)
    {
        var d=DisplayRect();
        return new PointF(Math.Clamp((p.X-d.X)*(float)original.Width/d.Width,0,original.Width-1),
            Math.Clamp((p.Y-d.Y)*(float)original.Height/d.Height,0,original.Height-1));
    }
    static RectangleF Rect(PointF[] pts)
    {
        float l=pts.Min(p=>p.X),t=pts.Min(p=>p.Y);
        return RectangleF.FromLTRB(l,t,pts.Max(p=>p.X),pts.Max(p=>p.Y));
    }
    float Factor=>Math.Max(.1f,original.Width/800f);
    Font MarkFont(Mark m)=>new("Segoe UI",Math.Max(14,m.Width*4)*Factor,FontStyle.Bold,GraphicsUnit.Pixel);
    RectangleF Bounds(Mark m)
    {
        if(m.Tool=="Text"){using var font=MarkFont(m);var size=TextRenderer.MeasureText(m.Text,font);return new RectangleF(m.Points[^1],size);}
        if(m.Tool=="Number"){float d=Math.Max(25,m.Width*6)*Factor;var q=m.Points[^1];return new(q.X-d/2,q.Y-d/2,d,d);}
        return Rect(m.Points);
    }
    static bool Resizable(Mark m)=>m.Tool is not ("Text" or "Number");
    RectangleF SelectionBox(Mark m){var b=Bounds(m);b.Inflate(5/Scale,5/Scale);return b;}
    RectangleF Handle(Mark m){var b=SelectionBox(m);float r=6/Scale;return new(b.Right-r,b.Bottom-r,2*r,2*r);}
    static float Distance(PointF p,PointF a,PointF b)
    {
        float dx=b.X-a.X,dy=b.Y-a.Y,t=Math.Clamp(((p.X-a.X)*dx+(p.Y-a.Y)*dy)/Math.Max(.001f,dx*dx+dy*dy),0,1);
        return MathF.Sqrt(MathF.Pow(p.X-a.X-t*dx,2)+MathF.Pow(p.Y-a.Y-t*dy,2));
    }
    bool Hit(Mark m,PointF p)
    {
        var b=Bounds(m);float tolerance=Math.Max(9/Scale,m.Width*Factor*1.5f);b.Inflate(tolerance,tolerance);
        if(!b.Contains(p))return false;
        if(m.Tool is "Pen" or "Arrow" or "Highlighter")
        {for(int i=1;i<m.Points.Length;i++)if(Distance(p,m.Points[i-1],m.Points[i])<=tolerance)return true;return false;}
        return true;
    }
    static IEnumerable<Mark> Ordered(IEnumerable<Mark> list)=>list.Where(m=>m.Tool!="Solid").Concat(list.Where(m=>m.Tool=="Solid"));
    void Down(object? sender,MouseEventArgs e)
    {
        if(e.Button!=MouseButtons.Left||!DisplayRect().Contains(e.Location))return;
        canvas.Focus();start=ImagePoint(e.Location);
        if(Tool=="Select")
        {
            var current=Selected;resizing=current!=null&&Resizable(current)&&Handle(current).Contains(start);
            var target=resizing?current:Ordered(marks).Reverse().FirstOrDefault(m=>Hit(m,start));
            selected=target?.Id;dragOriginal=target;dragBefore=target==null?null:marks.ToArray();
            drawing=target!=null;Sync();
        }
        else
        {
            if(Tool=="Text")
            {
                var value=AskText("");
                if(value!=null){Remember();var mark=new Mark(Guid.NewGuid(),"Text",new[]{start},color,(float)stroke.Value,value);marks.Add(mark);selected=mark.Id;Sync();}
                return;
            }
            string text=Tool=="Number"?(marks.Where(m=>m.Tool=="Number").Select(m=>int.TryParse(m.Text,out var n)?n:0).DefaultIfEmpty().Max()+1).ToString():"";
            pending=new Mark(Guid.NewGuid(),Tool,new[]{start,start},color,(float)stroke.Value,text);
            drawing=true;
        }
        if(drawing)canvas.Capture=true;
    }
    void OnCanvasMove(object? sender,MouseEventArgs e)
    {
        if(!drawing)return;var p=ImagePoint(e.Location);
        if(dragOriginal is Mark m)
        {
            float dx=p.X-start.X,dy=p.Y-start.Y;var b=Bounds(m);PointF[] pts;
            if(resizing)
            {
                if(Math.Abs(dx)+Math.Abs(dy)<.01f)return;
                var r=Rect(m.Points);float w=Math.Min(original.Width-r.Left,Math.Max(1,r.Width+dx)),h=Math.Min(original.Height-r.Top,Math.Max(1,r.Height+dy));
                pts=m.Points.Select((q,i)=>new PointF(r.Width>.01f?r.Left+(q.X-r.Left)*w/r.Width:r.Left+(i==0?0:w),
                    r.Height>.01f?r.Top+(q.Y-r.Top)*h/r.Height:r.Top+(i==0?0:h))).ToArray();
            }
            else
            {
                dx=Math.Clamp(dx,Math.Min(0,-b.Left),Math.Max(0,original.Width-b.Right));dy=Math.Clamp(dy,Math.Min(0,-b.Top),Math.Max(0,original.Height-b.Bottom));
                pts=m.Points.Select(q=>new PointF(q.X+dx,q.Y+dy)).ToArray();
            }
            Replace(m with{Points=pts});
        }
        else if(pending is Mark n)
        {
            pending=n with{Points=n.Tool is "Pen" or "Highlighter"?n.Points.Append(p).ToArray():new[]{start,p}};
        }
        canvas.Invalidate();
    }
    void Up(object? sender,MouseEventArgs e)
    {
        if(!drawing)return;OnCanvasMove(sender,e);drawing=false;canvas.Capture=false;
        if(dragOriginal is Mark m&&dragBefore!=null&&Selected is Mark now&&!m.Points.SequenceEqual(now.Points))
            Remember(dragBefore);
        else if(pending is Mark p)
        {
            var r=Rect(p.Points);
            if(p.Tool=="Number"||r.Width*Scale+r.Height*Scale>=2){Remember();marks.Add(p);selected=p.Id;}
        }
        pending=null;dragOriginal=null;dragBefore=null;resizing=false;Sync();
    }
    void PaintCanvas(object? sender,PaintEventArgs e)
    {
        var r=DisplayRect();var state=e.Graphics.Save();e.Graphics.TranslateTransform(r.X,r.Y);
        e.Graphics.ScaleTransform((float)r.Width/original.Width,(float)r.Height/original.Height);
        e.Graphics.SetClip(new Rectangle(0,0,original.Width,original.Height));
        DrawAll(e.Graphics,pending is Mark draft?marks.Append(draft):marks);
        if(Selected is Mark m)
        {
            using var white=new Pen(Color.White,3/Scale);using var blue=new Pen(Color.RoyalBlue,1.5f/Scale){DashStyle=DashStyle.Dash};
            var b=SelectionBox(m);e.Graphics.DrawRectangle(white,b.X,b.Y,b.Width,b.Height);e.Graphics.DrawRectangle(blue,b.X,b.Y,b.Width,b.Height);
            if(Resizable(m)){var k=Handle(m);e.Graphics.FillRectangle(Brushes.White,k);e.Graphics.DrawRectangle(blue,k.X,k.Y,k.Width,k.Height);}
        }
        e.Graphics.Restore(state);
    }
    void DrawAll(Graphics g,IEnumerable<Mark> list)
    {
        g.SmoothingMode=SmoothingMode.AntiAlias;g.DrawImage(original,new Rectangle(0,0,original.Width,original.Height));
        foreach(var m in Ordered(list))Draw(g,m);
    }
    void Draw(Graphics g,Mark m)
    {
        var a=m.Points[0];var b=m.Points[^1];var r=Rect(m.Points);float w=m.Width*Factor;
        using var p=new Pen(m.Tool=="Highlighter"?Color.FromArgb(85,m.Color):m.Color,m.Tool=="Highlighter"?Math.Max(12,w*3):w){StartCap=LineCap.Round,EndCap=LineCap.Round,LineJoin=LineJoin.Round};
        using var brush=new SolidBrush(m.Color);
        switch(m.Tool)
        {
            case "Arrow":p.EndCap=LineCap.ArrowAnchor;g.DrawLine(p,a,b);break;
            case "Rectangle":g.DrawRectangle(p,r.X,r.Y,r.Width,r.Height);break;
            case "Ellipse":if(r.Width>0&&r.Height>0)g.DrawEllipse(p,r);break;
            case "Text":using(var font=MarkFont(m))g.DrawString(m.Text,font,brush,b);break;
            case "Number":
                var circle=Bounds(m);g.FillEllipse(brush,circle);
                using(var font=new Font("Segoe UI",circle.Width*.52f,FontStyle.Bold,GraphicsUnit.Pixel))
                using(var align=new StringFormat{Alignment=StringAlignment.Center,LineAlignment=StringAlignment.Center})g.DrawString(m.Text,font,Brushes.White,circle,align);
                break;
            case "Solid":g.FillRectangle(Brushes.Black,r);break;
            case "Redact":Blur(g,r,m.Width);break;
            default:if(m.Points.Length>1)g.DrawLines(p,m.Points);break;
        }
    }
    void Blur(Graphics g,RectangleF region,float strength)
    {
        if(region.Width<1||region.Height<1)return;
        // Downsample the source pixels and interpolate smoothly on enlargement.
        // This is cosmetic masking, not an irreversible privacy guarantee.
        float factor=Math.Max(6,strength*3)*Factor;
        var source=Rectangle.Intersect(Rectangle.Ceiling(region),new Rectangle(0,0,original.Width,original.Height));
        if(source.Width<1||source.Height<1)return;
        using var reduced=new Bitmap(Math.Max(1,(int)(source.Width/factor)),Math.Max(1,(int)(source.Height/factor)));
        using(var small=Graphics.FromImage(reduced)){small.InterpolationMode=InterpolationMode.HighQualityBicubic;
            small.DrawImage(original,new Rectangle(0,0,reduced.Width,reduced.Height),source,GraphicsUnit.Pixel);}
        var state=g.Save();g.SetClip(region,CombineMode.Intersect);g.InterpolationMode=InterpolationMode.HighQualityBicubic;
        g.DrawImage(reduced,source);g.Restore(state);
    }
    Bitmap Flatten()
    {
        var result=new Bitmap(original.Width,original.Height,PixelFormat.Format32bppArgb);using var g=Graphics.FromImage(result);DrawAll(g,marks);return result;
    }
    void Save()
    {
        try
        {
            var path=savePath();
            using var dialog=new SaveFileDialog{Title="Save screenshot",InitialDirectory=Path.GetDirectoryName(path),FileName=Path.GetFileName(path),
                Filter=jpeg?"JPEG image (*.jpg)|*.jpg":"PNG image (*.png)|*.png",DefaultExt=jpeg?"jpg":"png",AddExtension=true,OverwritePrompt=true};
            if(dialog.ShowDialog(this)!=DialogResult.OK)return;
            using var result=Flatten();result.Save(dialog.FileName,jpeg?ImageFormat.Jpeg:ImageFormat.Png);
            hint.Text="Saved "+Path.GetFileName(dialog.FileName);
        }
        catch(Exception ex){MessageBox.Show(ex.Message,"Snapuccino");}
    }
    protected override void Dispose(bool disposing){if(disposing){tips.Dispose();original.Dispose();}base.Dispose(disposing);}
}
