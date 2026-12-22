using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Windows.Forms;
using System.Drawing;

namespace PmsSetup {
    internal static class SetupTest {
        static void Check(bool ok,string msg) {
            if(!ok) throw new Exception("Failed: "+msg);
            Console.WriteLine("PASS: "+msg);
        }
        static void Denied(Action action,string msg) {
            try {action();} catch(IOException) {Check(true,msg);return;}
            throw new Exception("Expected rejection: "+msg);
        }
        static string Unpack(string path,string root) {
            using(var stream=Assembly.LoadFrom(path).GetManifestResourceStream("payload.zip"))
                return Installer.Extract(stream,root);
        }
        [STAThread]
        public static int Main(string[] args) {
            try {Run(args);return 0;}
            catch(Exception e) {Console.Error.WriteLine(e.GetType().Name+": "+e.Message+" "+e.StackTrace);return 1;}
        }
        static void Run(string[] args) {
            string root=Path.GetFullPath(args[1]), codex=Path.Combine(root,"codex");
            string exe=Unpack(args[0],root);
            Check(File.Exists(exe) && Unpack(args[0],root)==exe,"repeat installer checks the same isolated files");
            var bin=Path.GetDirectoryName(exe);
            var s=new Store(root,bin);
            Application.EnableVisualStyles();
            using(var intro=new Home(s,codex)) {
                Check(intro.Controls[0].Controls.OfType<Button>().Any(b=>b.Text=="保存并继续"),"first run shows preferences");
            }
            Check(!s.Returning && s.Options.database==Path.Combine(root,"database","memory.sqlite3"),"default path");
            s.Options.database=Path.Combine(root,"中文 & 100%","memory.sqlite3");
            s.Options.hours=48;
            s.Options.update="link";
            Check(s.Open(true).Length==0,"first run creates empty private library");
            var one=s.Note("study","周日花艺课移到温室。");
            var two=s.Note("career","优先讨论产品体验。");
            Check(one!=null && two!=null && s.Note("career","电话 10000000000")==null,"explicit note and sensitive exclusion");
            var next=new Store(root,bin);
            Check(next.Returning && next.Options.hours==48 && next.Options.update=="link" &&
                next.Options.database==s.Options.database && next.Open(false).Length==2,"detect and reuse custom database and settings");
            var other=new Store(root,bin);
            other.Options.database=Path.Combine(root,"missing.db");
            Denied(()=>other.Open(false),"missing prior library never silently recreated");
            var dsh=new Client(next,Client.Dsh,codex);
            var peer=new Client(next,Client.Codex,codex);
            using(var picker=new Home(next,codex)) {
                var fields=picker.Controls[0].Controls;
                var list=fields.OfType<ListView>().Single();
                var confirm=fields.OfType<Button>().Single(b=>b.Text=="确认只读授权");
                var handle=list.Handle;
                Check(list.CheckedItems.Count==0 && !confirm.Enabled,"no preselected memories");
                list.Items[0].Checked=true;
                Check(confirm.Enabled && list.CheckedItems.Count==1,"explicit selection enables review");
                fields.OfType<ComboBox>().First().SelectedIndex=1;
                Check(fields.OfType<ListView>().Single().CheckedItems.Count==0,"switching client clears selection");
            }
            Check(dsh.Active()==null && peer.Active()==null,"no grant at setup");
            var stale=s.Catalog()[0];
            stale.text="edited";
            Denied(()=>dsh.Connect(new[]{stale},2),"stale picker content refused");
            dsh.Connect(new[]{one},2);
            Check(dsh.Active()!=null && peer.Active()==null,"Dsh grant does not authorize Codex");
            Denied(()=>dsh.Connect(new[]{two},2),"overlapping grant blocked");
            var launch=dsh.LaunchInfo(exe);
            Check(launch.EnvironmentVariables["PMS_PATCH"]==dsh.Patch && launch.Arguments.Contains("127.0.0.1") &&
                 launch.EnvironmentVariables["DSH_HOME"]==Path.Combine(root,"Harness") && !launch.Arguments.Contains("TOKEN"),
                 "isolated DSH launch plan, no client started");
            var stub=Path.Combine(root,"fake harness.cmd");
            File.WriteAllText(stub,"@echo off\r\nif not \"%~1\"==\"web\" exit /b 1\r\nif not exist \"%~3\" exit /b 2\r\nexit /b 0\r\n");
            var test=dsh.LaunchInfo(stub);
            test.CreateNoWindow=true;
            using(var child=System.Diagnostics.Process.Start(test)) {
                Check(child.WaitForExit(5000) && child.ExitCode==0,"quoted fake launcher receives configuration path");
            }
            var audit=Path.Combine(dsh.Folder,"audit.jsonl");
            var now=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            Store.Save(audit,"{\"event\":\"read_memory\",\"utc_ms\":1000,\"count\":1}\n"+
                "{\"event\":\"tools/list\",\"utc_ms\":"+now+",\"count\":0}\n");
            Check(dsh.LastRead().Contains("还没有"),"discovery and prior grant events do not count");
            File.AppendAllText(audit,"{\"event\":\"search_memory\",\"utc_ms\":"+now+",\"count\":1}\n");
            Check(dsh.LastRead().Contains("返回 1 条"),"read indicator reports tool count");
            Directory.CreateDirectory(codex);
            var config=Path.Combine(codex,"config.toml");
            string original="model = \"test\"\n[mcp_servers.other]\ncommand = \"fictional\"\n";
            Store.Save(config,"[mcp_servers.pms]\ncommand=\"existing\"");
            Denied(()=>peer.Connect(new[]{two},2),"do not overwrite unmanaged client server");
            Check(peer.Active()==null && File.ReadAllText(config).Contains("existing"),"failed setup cannot enable grant");
            Store.Save(config,original);
            peer.Connect(new[]{two},2);
            Check(File.ReadAllText(config).StartsWith(original) && File.ReadAllText(config+".before-pms")==original,"preserve other Codex settings");
            peer.Revoke();
            Check(peer.Active()==null && File.ReadAllText(config)==original && dsh.Active()!=null,"independent revoke and TOML restore");
            peer.Connect(new[]{two},2);
            var legacy=new Store(Path.Combine(root,"legacy"),bin);
            Directory.CreateDirectory(Path.GetDirectoryName(legacy.Options.database));
            File.Copy(s.Options.database,legacy.Options.database);
            var stamp=File.GetLastWriteTimeUtc(legacy.Options.database);
            Check(!legacy.Returning && legacy.Open(false).Length==2 && stamp==File.GetLastWriteTimeUtc(legacy.Options.database),
                "recognize a pre-wizard library without modifying it");
        }
    }
}
