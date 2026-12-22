using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace PmsSetup {
    public sealed class GrantInfo {
        public string client, database;
        public long expires, issued_ms;
        public bool enabled;
    }
    public sealed class Client {
        internal const string Dsh = "deepseek", Codex = "codex";
        readonly Store store;
        readonly string name, toml;
        internal readonly string Folder, Patch;
        internal Client(Store s, string target, string codexHome) {
            if(target!=Dsh && target!=Codex) throw new ArgumentException();
            store=s; name=target;
            Folder=Path.Combine(store.Root,"connections",target);
            Patch=Path.Combine(Folder,"web.yml");
            toml=Path.Combine(codexHome,"config.toml");
        }
        IEnumerable<string> Policies() {
            if (!Directory.Exists(Folder)) return new string[0];
            return Directory.GetFiles(Folder,"*.json").Where(p=>Regex.IsMatch(Path.GetFileName(p),"^[a-f0-9]{64}\\.json$"));
        }
        static long Now {get {return DateTimeOffset.UtcNow.ToUnixTimeSeconds();}}
        internal GrantInfo Active() {
            foreach(var path in Policies()) {
                var info=Store.Json.Deserialize<GrantInfo>(File.ReadAllText(path,Store.Utf));
                if(info.enabled && info.client==name && info.expires>Now) return info;
            }
            return null;
        }
        public sealed class Event {
            public string @event;
            public long utc_ms;
            public int count;
        }
        internal string LastRead() {
            var grant=Active();
            if(grant==null) return "授权已过期或撤销。";
            var file=Path.Combine(Folder,"audit.jsonl");
            if(File.Exists(file)) {
                // The service only logs timestamps, event types and counts.
                using(var stream=new FileStream(file,FileMode.Open,FileAccess.Read,FileShare.ReadWrite)) {
                    if(stream.Length>16384) stream.Seek(-16384,SeekOrigin.End);
                    using(var reader=new StreamReader(stream)) {
                        if(stream.Position>0) reader.ReadLine();
                        foreach(var line in reader.ReadToEnd().Split('\n').Reverse()) {
                            if(String.IsNullOrWhiteSpace(line)) continue;
                            var e=Store.Json.Deserialize<Event>(line);
                            if(e.utc_ms<grant.issued_ms) continue;
                            if(e.@event=="search_memory" || e.@event=="read_memory" || e.@event=="get_current_context")
                                return "最近一次查询   "+DateTimeOffset.FromUnixTimeMilliseconds(e.utc_ms).LocalDateTime.ToString("MM-dd HH:mm:ss")
                                    +"   ·   "+e.@event+"   ·   返回 "+e.count+" 条";
                        }
                    }
                }
            }
            return "还没有看到实际查询。请在客户端发出请求后刷新。";
        }
        // Only touch the exact TOML stanza this wizard wrote. Never rewrite a third-party entry.
        string BlockFile { get {return Path.Combine(Folder,"managed.txt");} }
        void ConfigureCodex(string block) {
            var current=File.Exists(toml)?File.ReadAllText(toml,Store.Utf):"";
            if(File.Exists(BlockFile)) {
                var old=File.ReadAllText(BlockFile,Store.Utf);
                if(old.Length>0 && current.EndsWith(old,StringComparison.Ordinal)) current=current.Substring(0,current.Length-old.Length);
                else if(old.Length>0 && current.Contains(old)) current=current.Replace(old,"");
                else if(block==null) return;
            } else if(block==null) return;
            if(block!=null && Regex.IsMatch(current,@"(?im)^\s*(\[+\s*[""']?mcp_servers[""']?\s*(\.\s*[""']?pms\b|\])|[""']?mcp_servers[""']?\s*[=.])"))
                throw new IOException("已有 PMS 或自定义 MCP 配置。请先检查 Codex 配置，向导不会覆盖。");
            if(!String.IsNullOrWhiteSpace(current) && !File.Exists(toml+".before-pms"))
                File.Copy(toml,toml+".before-pms");
            if(block!=null) Store.Save(BlockFile,block);
            Store.Save(toml,current+block);
            if(block==null && File.Exists(BlockFile)) File.Delete(BlockFile);
        }
        internal void Revoke() {
            // Invalidate the capability even if the client configuration is no longer writable.
            foreach(var path in Policies()) File.Delete(path);
            if(name==Codex) ConfigureCodex(null);
            if(File.Exists(Patch)) File.Delete(Patch);
            var config=Path.Combine(Folder,"mcp.json");
            if(File.Exists(config)) File.Delete(config);
        }
        internal void Connect(Entry[] items, int hours) {
            if(Active()!=null) throw new IOException("请先撤销这个客户端的旧授权。");
            if(hours<1 || hours>2160 || items.Length==0) throw new ArgumentException("请选择记忆和有效期限。");
            var fresh=store.Catalog();
            var scopes=items.GroupBy(r=>r.project).Select(g=>new {
                project=g.Key, records=g.Select(r=>{
                    if(!fresh.Any(x=>x.project==r.project && x.id==r.id && x.revision==r.revision &&
                        x.sha256==r.sha256 && x.text==r.text)) throw new IOException("记忆已变化。请刷新后重新勾选。");
                    return new {r.id,r.revision,r.sha256};
                }).ToArray()
            }).ToArray();
            if(scopes.Length>8 || scopes.Any(g=>g.records.Length>256)) throw new ArgumentException("每次最多 8 个项目，每项目最多 256 条。");
            var bytes=new byte[32];
            using(var rng=RandomNumberGenerator.Create()) rng.GetBytes(bytes);
            var token=Store.Hex(bytes);
            var policy=Store.Json.Serialize(new { format="pms-access/1",client=name,enabled=true,issued_ms=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                expires=Now+3600L*hours,database=store.Options.database,scopes });
            if(Store.Utf.GetByteCount(policy)>256*1024) throw new ArgumentException("授权过大，请减少选中的记录。");
            var command=Path.Combine(store.Bin,"pms-mcp.exe").Replace('\\','/');
            var path=Folder.Replace('\\','/');
            var args=new[]{"--access",path};
            var config=new {mcpServers=new {pms=new {command,args,env=new {PMS_ACCESS_TOKEN=token}}}};
            var keyfile=Path.Combine(Folder,Store.Digest(token)+".json");
            Store.Save(Path.Combine(Folder,"mcp.json"),Store.Json.Serialize(config));
            if(name==Dsh) {
                Store.Save(Patch,"- id: mcp-manager\n  config:\n    servers:\n      pms:\n        transport: stdio\n"+
                    "        command: '"+command.Replace("'","''")+"'\n        args: ['--access', '"+path.Replace("'","''")+"']\n"+
                    "        env:\n          PMS_ACCESS_TOKEN: '"+token+"'\n        enabled: true\n");
            } else {
                ConfigureCodex("\n# PMS managed connection\n[mcp_servers.pms]\ncommand = "+Store.Json.Serialize(command)+
                    "\nargs = "+Store.Json.Serialize(args)+"\nenv = { PMS_ACCESS_TOKEN = \""+token+"\" }\n");
            }
            // Installation errors before this last atomic write leave an unusable token.
            Store.Save(keyfile,policy);
        }
        internal static string FindHarness() {
            foreach(string root in new[]{Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)+"\\Programs",
                                         Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles)}) {
                var exe=Path.Combine(root,"DeepSeek Harness","resources","runtime","cli","bin","dsh.cmd");
                if(File.Exists(exe)) return exe;
            }
            return null;
        }
        internal ProcessStartInfo LaunchInfo(string harness) {
            if(name!=Dsh || Active()==null || !File.Exists(Patch)) throw new IOException("请先完成 DeepSeek 授权。");
            if(String.IsNullOrEmpty(harness) || !File.Exists(harness))
                throw new IOException("未找到 DeepSeek Harness。请安装官方 Windows 桌面版后再试。");
            var home=Path.Combine(store.Root,"Harness");
            var empty=Directory.CreateDirectory(Path.Combine(home,"workspace")).FullName;
            // Expand user paths once, inside quotes. Keep credentials out of the command line.
            var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"cmd.exe"),
                "/d /v:off /s /c \"\"%PMS_DSH%\" web --patch \"%PMS_PATCH%\" --host 127.0.0.1 --port 0\"") {
                UseShellExecute=false, WorkingDirectory=empty, CreateNoWindow=false
            };
            start.EnvironmentVariables["PMS_DSH"]=harness;
            start.EnvironmentVariables["PMS_PATCH"]=Patch;
            start.EnvironmentVariables["DSH_HOME"]=home;
            return start;
        }
    }
}
