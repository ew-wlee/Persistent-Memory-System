using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace PmsSetup {
    internal sealed class Home : Form {
        readonly Store store;
        readonly string codexHome;
        readonly Panel body=new Panel {Dock=DockStyle.Fill, AutoScroll=true, BackColor=Color.White};
        static readonly Color Ink=Color.FromArgb(25,45,62), Teal=Color.FromArgb(0,100,94);
        readonly int[] hours={2,24,48,168,720};
        readonly string[] periods={"2 小时","1 天","2 天","7 天","30 天"};
        Entry[] rows;
        int target;
        bool remind;
        string harness=Client.FindHarness();
        static string Local { get { return Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); } }
        [STAThread]
        static void Main() {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool first;
            using(var mutex=new System.Threading.Mutex(true,@"Local\PMS-Home-06",out first)) {
                if(!first) {MessageBox.Show("PMS 已经打开，请切换到原窗口。","PMS");return;}
                try {
                    var home=Environment.GetEnvironmentVariable("CODEX_HOME");
                    if(String.IsNullOrEmpty(home)) home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".codex");
                    Application.Run(new Home(new Store(Path.Combine(Local,"PMS"),Application.StartupPath),home));
                } catch(Exception e) { MessageBox.Show(e.Message,"PMS",MessageBoxButtons.OK,MessageBoxIcon.Warning); }
            }
        }
        internal Home(Store s,string codex) {
            store=s; codexHome=codex;
            Font=new Font("Microsoft YaHei UI",10);
            Text="PMS   /   个人记忆   ·   0.6.0 预览版";
            ForeColor=Ink; StartPosition=FormStartPosition.CenterScreen;
            AutoScaleMode=AutoScaleMode.None;
            ClientSize=new Size(752,648);
            MinimumSize=new Size(655,480);
            Controls.Add(body);
            if(s.Returning && File.Exists(s.Options.database)) {
                rows=store.Catalog(); remind=store.Options.remind; Connections();
            } else Preferences();
        }
        void ResetPage(string subtitle,string title) {
            body.SuspendLayout();
            body.AutoScrollPosition=Point.Empty;
            while(body.Controls.Count>0) body.Controls[0].Dispose();
            LabelAt("PMS     /     "+subtitle,32,19,434,25,10,true).ForeColor=Teal;
            LabelAt(title,30,48,434,42,17,true);
        }
        void Done() { body.ResumeLayout(true); }
        T Place<T>(T c,int x,int y,int w,int h) where T:Control {
            c.SetBounds(x,y,w,h);
            body.Controls.Add(c);
            return c;
        }
        Label LabelAt(string text,int x,int y,int w,int h,float size=10,bool bold=false) {
            return Place(new Label {Text=text,UseMnemonic=false,Font=new Font(Font.FontFamily,size,bold?FontStyle.Bold:FontStyle.Regular)},x,y,w,h);
        }
        Button Btn(string title,int x,int y,int width,Action click,bool primary=false) {
            var b=Place(new Button {Text=title,FlatStyle=FlatStyle.Flat,UseMnemonic=false,
                BackColor=primary?Teal:Color.FromArgb(238,244,245), ForeColor=primary?Color.White:Ink},x,y,width,38);
            b.FlatAppearance.BorderSize=0;
            b.Click+=(o,e)=>{
                try { UseWaitCursor=true; click(); }
                catch(Exception ex) { Done(); Info(ex.Message); }
                finally { UseWaitCursor=false; }
            };
            return b;
        }
        ComboBox Pick(string[] items,int index,int x,int y,int w) {
            var box=Place(new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList},x,y,w,32);
            box.Items.AddRange(items); box.SelectedIndex=Math.Max(0,index);
            return box;
        }
        void Info(string message) { MessageBox.Show(this,message,"PMS",MessageBoxButtons.OK,MessageBoxIcon.Information); }
        bool Confirm(string message) { return MessageBox.Show(this,message,"PMS",MessageBoxButtons.YesNo,
            MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)==DialogResult.Yes; }
        void Preferences() {
            ResetPage("01    本机设置",File.Exists(store.Options.database)?"已找到你的记忆库":"设置你的个人记忆库");
            LabelAt("数据位置     ·     默认保存在当前 Windows 账户下",32,102,680,27,11,true);
            var path=Place(new TextBox{Text=store.Options.database,ReadOnly=true},32,137,682,32);
            bool create=!store.Returning && !File.Exists(path.Text);
            Btn("选择已有记忆库",32,176,167,delegate {
                using(var d=new OpenFileDialog{Filter="SQLite |*.sqlite3;*.db;*.sqlite|全部文件|*.*"}) {
                    if(d.ShowDialog(this)==DialogResult.OK) {path.Text=d.FileName; create=false;}
                }
            });
            Btn("选择新库位置",210,176,155,delegate {
                using(var d=new SaveFileDialog{Filter="PMS |*.sqlite3",FileName="memory.sqlite3",OverwritePrompt=false}) {
                    if(d.ShowDialog(this)!=DialogResult.OK) return;
                    if(File.Exists(d.FileName)) {Info("已有文件不会被覆盖。需要复用时请选择已有记忆库。");return;}
                    path.Text=d.FileName;create=true;
                }
            });
            LabelAt("使用本机明文 SQLite 文件。请选择私人目录，避免共享盘或源码目录。切换库不会搬移数据，也不会撤销原有授权。",32,229,677,55);
            LabelAt("记忆更新",32,290,250,26,11,true);
            LabelAt("默认授权期限",412,290,280,26,11,true);
            var method=Pick(new[]{"由我主动添加","每次打开 PMS 时提醒我补充"},store.Options.remind?1:0,32,322,340);
            var duration=Pick(periods,Array.IndexOf(hours,store.Options.hours),412,322,240);
            LabelAt("不会监听对话或自动采集历史。新增记忆只保存在本机，分享时需单独勾选。",32,369,675,48);
            LabelAt("软件更新",32,418,250,26,11,true);
            var updates=Pick(new[]{"手动查看版本","启动时显示版本下载入口"},store.Options.update=="link"?1:0,32,450,340);
            LabelAt("不会后台联网检查或静默安装。",390,453,312,45);
            LabelAt("下一步只在本机读取可共享条目，尚不会给任何客户端授权。",32,524,674,46);
            Btn("保存并继续",534,575,180,delegate {
                var before=store.Options;
                try {
                    store.Options=new Settings{database=path.Text,hours=hours[duration.SelectedIndex],
                        remind=method.SelectedIndex==1,update=updates.SelectedIndex==1?"link":"manual"};
                    rows=store.Open(create);
                } catch {store.Options=before;throw;}
                Connections();
            },true);
            Btn("查看发行版",32,575,142,Releases);
            Done();
        }
        void Releases() {
            Process.Start(new ProcessStartInfo("https://github.com/ew-wlee/Persistent-Memory-System/releases"){UseShellExecute=true});
        }
        Client Current() {return new Client(store,target==0?Client.Dsh:Client.Codex,codexHome);}
        void Connections() {
            var conn=Current();
            var grant=conn.Active();
            ResetPage("02    客户端与授权",grant!=null?"已配置只读授权":rows.Length==0?"先添加一条记忆":"选择要接入的客户端");
            Btn("设置",605,23,105,Preferences);
            if(store.Options.update=="link") Btn("查看新版",474,23,122,Releases);
            var which=Pick(new[]{"DeepSeek Harness","Codex"},target,32,99,255);
            which.SelectedIndexChanged+=delegate {target=which.SelectedIndex;Connections();};
            var status=LabelAt(grant==null?"未授权   ·   仅共享勾选的版本":
                "已授权至 "+DateTimeOffset.FromUnixTimeSeconds(grant.expires).LocalDateTime.ToString("yyyy-MM-dd HH:mm"),310,101,390,29);
            status.ForeColor=Teal;
            if(grant!=null) {
                LabelAt("授权对应的数据库",32,162,620,30,11,true);
                Place(new TextBox{ReadOnly=true,Text=grant.database},32,205,676,30);
                LabelAt(grant.database!=store.Options.database
                    ?"授权仍指向之前的记忆库。如需使用刚选的库，请先撤销旧授权，再重新选择。"
                    :"新加入或修改的记忆不会自动共享。需要变更范围时请先撤销，再重新选择。撤权阻止后续读取，已发出的对话副本仍由客户端保管。",32,258,655,76);
                LabelAt(target==0?"点击下方按钮打开专用浏览器界面。首次按提示设置模型，密钥只填在客户端设置中。保留启动窗口，使用结束后关闭它。":
                    "已写入 Codex 用户配置。完全退出并重开 Codex，在新会话里使用 PMS。",32,341,657,71);
                LabelAt("第一次可以问  “请查一下 PMS，根据已授权的记忆，告诉我之前做过什么决定。”",32,423,665,61,11,true);
                var activity=LabelAt("点击刷新查看最近一次实际查询。",32,495,550,53);
                Btn("刷新",604,486,104,delegate {
                    if(conn.Active()==null) Connections();
                    else activity.Text=conn.LastRead();
                });
                Btn("撤销授权",32,560,132,delegate {
                    if(Confirm("立即撤销该客户端的 PMS 读取权限？")) {conn.Revoke();Connections();}
                });
                Btn("添加本地记忆",175,560,147,NewNote);
                if(target==0) Btn("打开 DeepSeek Harness",458,560,250,delegate {
                    if(harness==null) {
                        using(var d=new OpenFileDialog{Title="选择 DeepSeek Harness 自带的 dsh.cmd",Filter="DeepSeek Harness |dsh.cmd"}) {
                            if(d.ShowDialog(this)!=DialogResult.OK) return;
                            harness=d.FileName;
                        }
                    }
                    Process.Start(conn.LaunchInfo(harness));
                },true);
                else Btn("完成",553,560,155,Close,true);
                Done();return;
            }
            LabelAt(rows.Length==0?"本库暂无可共享记录。添加一条不敏感的项目决定，保存后再勾选。":"勾选允许读取的记忆，选中行可看完整内容。",32,147,510,52);
            Btn("＋ 添加记忆",562,143,150,NewNote);
            var list=Place(new ListView{View=View.Details,CheckBoxes=true,FullRowSelect=true,
                MultiSelect=false,HideSelection=false,HeaderStyle=ColumnHeaderStyle.Nonclickable},32,198,678,176);
            list.Columns.Add("项目",163);list.Columns.Add("记忆",485);
            foreach(var r in rows) list.Items.Add(new ListViewItem(new[]{r.project,r.text.Replace("\n"," ")}));
            var preview=Place(new TextBox{ReadOnly=true,Multiline=true,ScrollBars=ScrollBars.Vertical},32,381,678,70);
            list.SelectedIndexChanged+=delegate {if(list.SelectedIndices.Count>0) preview.Text=rows[list.SelectedIndices[0]].text;};
            LabelAt(target==0?"使用独立的 DeepSeek Harness 本机 Web 入口，不更改原桌面配置。云端模型可能收到所选正文，客户端内其他会话也可读取。":
                "将在 Codex 用户配置中添加 PMS 只读服务。该客户端的会话可访问所选正文，内容可能发送给云端模型。",32,464,670,68);
            var period=Pick(periods,Array.IndexOf(hours,store.Options.hours),32,565,140);
            var counter=LabelAt("已选 0 条",194,570,200,35);
            var grantButton=Btn("确认只读授权",502,560,208,delegate {
                var selected=list.CheckedIndices.Cast<int>().Select(i=>rows[i]).ToArray();
                string details=String.Join("\n\n",selected.Select(r=>r.project+"   /   "+r.text));
                if(!Review(which.Text+"   ·   "+period.Text,details)) return;
                conn.Connect(selected,hours[period.SelectedIndex]);
                Connections();
            },true);
            grantButton.Enabled=false;
            list.ItemChecked+=delegate {
                counter.Text="已选 "+list.CheckedItems.Count+" 条";
                grantButton.Enabled=list.CheckedItems.Count>0;
            };
            Done();
        }
        bool Review(string name,string content) {
            using(var f=new Form{Text="确认共享范围   /   "+name,Font=Font,ClientSize=new Size(614,433),
                StartPosition=FormStartPosition.CenterParent,MinimizeBox=false,MaximizeBox=false,FormBorderStyle=FormBorderStyle.FixedDialog}) {
                var text=new TextBox{ReadOnly=true,Multiline=true,ScrollBars=ScrollBars.Vertical,Text=content.Replace("\n","\r\n")};
                text.SetBounds(18,18,578,302);f.Controls.Add(text);
                var l=new Label{Text="所选全文可能发送给模型服务。仅当你愿意共享这些内容时继续。"};
                l.SetBounds(18,332,586,36);f.Controls.Add(l);
                var ok=new Button{Text="允许共享",DialogResult=DialogResult.OK};
                ok.SetBounds(450,377,144,38);f.Controls.Add(ok);
                var cancel=new Button{Text="返回检查",DialogResult=DialogResult.Cancel};
                cancel.SetBounds(18,377,144,38);f.Controls.Add(cancel);f.CancelButton=cancel;
                return f.ShowDialog(this)==DialogResult.OK;
            }
        }
        void NewNote() {
            ResetPage("本地记忆","添加一条你希望保留的事实或决定");
            LabelAt("项目名称",32,116,660,30);
            var project=Place(new ComboBox{Text="我的项目"},32,151,674,35);
            project.Items.AddRange(rows.Select(r=>r.project).Distinct().ToArray());
            LabelAt("记忆内容     ·     最多 500 字。不要填写密码、密钥或敏感信息。",32,211,674,32);
            var note=Place(new TextBox{Multiline=true,MaxLength=500,ScrollBars=ScrollBars.Vertical},32,252,674,171);
            LabelAt("例如，周日的花艺课因下雨改到玻璃温室。保存后默认不对外分享。",32,445,664,65);
            Btn("返回",32,560,133,Connections);
            Btn("保存到本机",520,560,185,delegate {
                var saved=store.Note(project.Text,note.Text);
                rows=store.Catalog();
                if(saved==null) Info("已保存到本机，但这条内容不满足共享条件。");
                Connections();
            },true);
            Done();
        }
        protected override void OnShown(EventArgs e) {
            base.OnShown(e);
            if(remind && Confirm("这次有新的项目决定需要补充吗？")) NewNote();
        }
    }
}
