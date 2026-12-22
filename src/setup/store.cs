using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace PmsSetup {
    public sealed class Entry {
        public string project, id, text, sha256;
        public int revision;
    }
    public sealed class Settings {
        public string database, update;
        public bool remind;
        public int hours;
    }
    public sealed class Catalog { public Entry[] records; }

    // The picker only runs on the owner's desktop. No credentials or bodies on argv.
    public sealed class Store {
        internal static readonly UTF8Encoding Utf = new UTF8Encoding(false, true);
        internal static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };
        internal readonly string Root, Bin;
        readonly string settingsFile;
        public Settings Options;
        public bool Returning { get { return File.Exists(settingsFile); } }
        public Store(string root, string bin) {
            Root = root;
            Bin = bin;
            settingsFile = Path.Combine(root, "preferences.json");
            Options = Returning ? Json.Deserialize<Settings>(File.ReadAllText(settingsFile, Utf))
                : new Settings { database = Path.Combine(root, "database", "memory.sqlite3"), hours = 24, update = "manual" };
            if (Options == null || String.IsNullOrEmpty(Options.database) || !Path.IsPathRooted(Options.database))
                throw new InvalidDataException("设置损坏。请检查 preferences.json，原库不会被替换。");
        }
        internal static void Save(string path, string data) {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string tmp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try {
                File.WriteAllText(tmp, data, Utf);
                if (File.Exists(path)) File.Replace(tmp, path, null);
                else File.Move(tmp, path);
            } finally { if (File.Exists(tmp)) File.Delete(tmp); }
        }
        internal static string Quote(string value) {
            return "\"" + Regex.Replace(value, "(\\\\*)\"", "$1$1\\\"") +
                new string('\\', value.Length - value.TrimEnd('\\').Length) + "\"";
        }
        string Cli(params string[] args) {
            var start = new ProcessStartInfo(Path.Combine(Bin, "pms.exe"),
                String.Join(" ", args.Concat(new[]{"--db",Options.database}).Select(Quote))) {
                UseShellExecute=false, CreateNoWindow=true, WorkingDirectory=Bin,
                RedirectStandardOutput=true, RedirectStandardError=true,
                StandardOutputEncoding=Utf, StandardErrorEncoding=Utf
            };
            using (var proc = Process.Start(start)) {
                var output = proc.StandardOutput.ReadToEndAsync();
                var error = proc.StandardError.ReadToEndAsync();
                if (!proc.WaitForExit(60000)) { proc.Kill(); throw new TimeoutException("本地记忆库响应超时。"); }
                if (proc.ExitCode != 0) throw new IOException("本地操作失败。请检查所选库、文件权限及 VC++ x64 运行库。\n" + error.Result.Trim());
                return output.Result;
            }
        }
        internal Entry[] Catalog() {
            return Json.Deserialize<Catalog>(Cli("catalog")).records;
        }
        internal Entry[] Open(bool create) {
            if (!File.Exists(Options.database)) {
                if (!create) throw new IOException("找不到原记忆库，请重新选择已有文件。");
                Cli("init");
            }
            var result = Catalog();
            SaveOptions();
            return result;
        }
        internal void SaveOptions() { Save(settingsFile, Json.Serialize(Options)); }

        // A first, explicitly saved note makes a new, empty installation usable immediately.
        internal Entry Note(string project, string body) {
            project = project.Trim();
            body = body.Trim();
            if (body.Length == 0 || body.Length > 500 || project.Length == 0 || Utf.GetByteCount(project)>128 ||
                project.StartsWith("--") || project.IndexOfAny(",@\r\n\t".ToCharArray()) >= 0)
                throw new ArgumentException("请输入有效项目名和 1–500 字记忆。项目名不能含逗号、@ 或以 -- 开头。");
            string id = "N" + Guid.NewGuid().ToString("N");
            string file = Path.Combine(Root, id + ".json");
            var note = new {project, id, revision=1, kind="note", text=body, source="owner", source_ref=id, status="active"};
            try {
                Save(file, Json.Serialize(new {format="pms-handoff/1",project,seed_records=new[]{note}}));
                Cli("import", "--project", project, "--file", file, "--confirm", id+"@1");
            } finally { if (File.Exists(file)) File.Delete(file); }
            return Catalog().FirstOrDefault(r=>r.project==project && r.id==id);
        }
        internal static string Hex(byte[] bytes) { return BitConverter.ToString(bytes).Replace("-","").ToLowerInvariant(); }
        internal static string Digest(string text) {
            using (var sha=SHA256.Create()) return Hex(sha.ComputeHash(Utf.GetBytes(text)));
        }
    }
}
