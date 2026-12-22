using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;

namespace PmsSetup {
    internal static class Installer {
        static bool Equal(Stream a,Stream b) {
            using(var h=SHA256.Create()) return h.ComputeHash(a).SequenceEqual(h.ComputeHash(b));
        }
        // A package is installed in its own directory. Never unpack into an existing installation.
        internal static string Extract(Stream zip,string root) {
            string hash;
            using(var sha=SHA256.Create()) hash=BitConverter.ToString(sha.ComputeHash(zip)).Replace("-","").Substring(0,16);
            zip.Position=0;
            var dest=Path.Combine(root,"0.6.0-"+hash);
            using(var payload=new ZipArchive(zip,ZipArchiveMode.Read)) {
                if(payload.GetEntry("PMS-Home.exe")==null || payload.GetEntry("pms-mcp.exe")==null)
                    throw new InvalidDataException("安装包不完整。");
                bool installed=Directory.Exists(dest);
                string target=installed?dest:dest+"-"+Guid.NewGuid().ToString("N");
                foreach(var entry in payload.Entries) {
                    string path=Path.GetFullPath(Path.Combine(target,entry.FullName));
                    if(!path.StartsWith(target+"\\",StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("安装路径异常。");
                    if(installed) {
                        using(var a=entry.Open())
                        using(var b=File.OpenRead(path))
                            if(!Equal(a,b)) throw new InvalidDataException("已有程序与安装包不一致。请检查 "+path);
                    } else {
                        Directory.CreateDirectory(Path.GetDirectoryName(path));
                        using(var a=entry.Open())
                        using(var b=new FileStream(path,FileMode.CreateNew,FileAccess.Write)) a.CopyTo(b);
                    }
                }
                if(!installed) Directory.Move(target,dest);
            }
            return Path.Combine(dest,"PMS-Home.exe");
        }
        [STAThread]
        public static void Main() {
            Application.EnableVisualStyles();
            string root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"PMS","apps");
            if(MessageBox.Show("将 PMS 0.6.0 安装到当前账户，并添加「PMS 个人记忆」开始菜单入口。\n\n"+
                root+"\n\n不会读取聊天记录或给客户端授权。下一步由你确认记忆位置。","安装 PMS  ·  Windows x64",
                MessageBoxButtons.OKCancel,MessageBoxIcon.Information)!=DialogResult.OK) return;
            try {
                string exe;
                using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
                    exe=Extract(stream,root);
                try {
                    dynamic shell=Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
                    dynamic link=shell.CreateShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs),"PMS 个人记忆.lnk"));
                    link.TargetPath=exe; link.WorkingDirectory=Path.GetDirectoryName(exe);link.Save();
                } catch { MessageBox.Show("未能创建开始菜单入口。以后可直接打开\n"+exe,"PMS"); }
                Process.Start(new ProcessStartInfo(exe){WorkingDirectory=Path.GetDirectoryName(exe),UseShellExecute=false});
            } catch(Exception ex) {MessageBox.Show(ex.Message,"安装未完成",MessageBoxButtons.OK,MessageBoxIcon.Warning);}
        }
    }
}
