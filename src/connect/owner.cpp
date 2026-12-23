#include "owner.hpp"
#include "../mcp/access.hpp"
#include <regex>
#include <fstream>
#include <utility>

namespace pms {
using namespace std;

string readFile(const fs::path &path) {
    ifstream in(path, ios::binary);
    require(in.good(), "Missing file");
    return {istreambuf_iterator<char>(in), {}};
}
namespace {
void save(const fs::path &path, const string &data) {
    fs::create_directories(path.parent_path());
    auto tmp = path.parent_path() / (randomKey() + ".tmp");
    ofstream out(tmp, ios::binary);
    out << data;
    out.close();
    require(out.good(), "Cannot save");
    fs::rename(tmp, path);
}
string portable(const fs::path &path) {
    auto s = pathText(path);
#ifdef _WIN32
    replace(s.begin(), s.end(), '\\', '/');
#endif
    return s;
}
fs::path codexConfig() {
#ifdef _WIN32
    auto custom = _wgetenv(L"CODEX_HOME");
    auto home = _wgetenv(L"USERPROFILE");
#else
    auto custom = getenv("CODEX_HOME");
    auto home = getenv("HOME");
#endif
    require((custom && *custom) || (home && *home), "Missing home");
    auto root = custom && *custom ? fs::path(custom) : fs::path(home) / ".codex";
    require(root.is_absolute(), "Absolute CODEX_HOME required");
    return root / "config.toml";
}
void codex(const fs::path &folder, const string &block) {
    auto config = codexConfig(), managed = folder / "managed.txt";
    auto current = fs::exists(config) ? readFile(config) : "";
    auto original = current;
    if (fs::exists(managed)) {
        auto old = readFile(managed);
        auto pos = current.find(old);
        if (pos != string::npos && !old.empty())
            current.erase(pos, old.size());
    }
    if (!block.empty()) {
        static const regex conflict(
            R"p((^|\n)[ \t]*(\[+[ \t]*["']?mcp_servers["']?[ \t]*(\.[ \t]*["']?pms\b|\])|["']?mcp_servers["']?[ \t]*[=.]))p",
            regex::icase);
        if (regex_search(current, conflict) || fs::is_symlink(config))
            throw OwnerError("发现已有的自定义 MCP 配置或链接，未覆盖。请先检查 Codex 设置。");
        auto backup = config;
        backup += ".before-pms";
        if (!original.empty() && !fs::exists(backup))
            fs::copy_file(config, backup);
        save(managed, block);
    }
    if (current + block != original) {
        require(!fs::exists(config) || readFile(config) == original, "Config changed");
        save(config, current + block);
    }
    if (block.empty())
        fs::remove(managed);
}
vector<fs::path> policies(const fs::path &dir) {
    vector<fs::path> files;
    if (fs::exists(dir))
        for (auto &f : fs::directory_iterator(dir))
            if (f.path().extension() == ".json" && access_control::hexDigest(pathText(f.path().stem())))
                files.push_back(f.path());
    return files;
}
int64_t now() {
    return chrono::duration_cast<chrono::seconds>(chrono::system_clock::now().time_since_epoch()).count();
}
J grantStatus(const fs::path &folder) {
    for (auto &file : policies(folder)) {
        try {
            auto doc = J::parse(readFile(file));
            if (doc.at("enabled") == true && doc.at("expires") > now()) {
                bool legacy = doc.at("format") == "pms-access/1";
                return {{"mode", legacy ? "records" : doc.at("mode").get<string>()},
                        {"write", !legacy && doc.at("write") == true},
                        {"expires", doc.at("expires")},
                        {"projects", doc.value("projects", J::array())},
                        {"legacy", legacy}};
            }
        } catch (...) {
            return {{"mode", "unknown"}, {"write", false}, {"expires", 0}};
        }
    }
    return nullptr;
}
void revoke(const fs::path &folder, const string &client) {
    for (auto &file : policies(folder))
        fs::remove(file);
    if (client == "codex")
        codex(folder, "");
    fs::remove(folder / "mcp.json");
    fs::remove(folder / "web.yml");
}
void grant(const fs::path &folder, const fs::path &db, const string &client, const J &input, const J &rows) {
    if (!grantStatus(folder).is_null())
        throw OwnerError("此客户端已有授权。请先撤销，再确认新的范围。");
    auto mode = input.at("mode").get<string>();
    bool write = input.at("write").get<bool>();
    auto hours = positive(input.at("hours").dump(), 2160);
    J doc = {{"format", "pms-access/2"}, {"client", client}, {"database", pathText(db)},       {"mode", mode},
             {"enabled", true},          {"write", write},   {"expires", now() + hours * 3600}};
    if (mode == "projects") {
        auto projects = input.at("projects").get<set<string>>();
        require(!projects.empty(), "Projects required");
        for (auto &p : projects)
            require(identifier(p) == p && sensitivity(p) == "personal", "Project unavailable");
        doc["projects"] = projects;
    } else if (mode == "records") {
        auto &pins = input.at("records");
        require(!write && pins.is_array() && !pins.empty(), "Read only");
        map<string, J> groups;
        set<string> ids;
        for (auto &pin : pins) {
            auto key = pin.at("id").get<string>();
            auto row = find_if(rows.begin(), rows.end(), [&](auto &r) {
                return r.at("id") == key && r.at("revision") == pin.at("revision") &&
                       r.at("sha256") == pin.at("sha256");
            });
            require(row != rows.end() && ids.insert(key).second, "Selection changed");
            groups[row->at("project").get<string>()].push_back({{"id", key.substr(key.find('@') + 1)},
                                                                {"revision", row->at("revision")},
                                                                {"sha256", row->at("sha256")}});
        }
        for (auto &[project, records] : groups)
            doc["scopes"].push_back({{"project", project}, {"records", records}});
    } else
        require(mode == "all", "Unknown mode");
    auto policy = doc.dump();
    require(policy.size() <= 256 * 1024, "Too many pins");
    auto token = randomKey();
#ifdef _WIN32
    auto command = portable(programDir() / "pms-mcp.exe");
#else
    auto command = portable(programDir() / "pms-mcp");
#endif
    J args = {"--access", portable(folder)};
    J config = {{"command", command}, {"args", args}, {"env", {{"PMS_ACCESS_TOKEN", token}}}};
    J servers = {{"mcpServers", {{"pms", config}}}};
    if (client == "codex") {
        codex(folder, "\n# PMS managed connection\n[mcp_servers.pms]\ncommand = " + J(command).dump() +
                          "\nargs = " + args.dump() + "\nenv = { PMS_ACCESS_TOKEN = \"" + token + "\" }\n");
    } else {
        save(folder / "web.yml", "- id: mcp-manager\n  config:\n    servers:\n      pms:\n"
                                 "        transport: stdio\n        command: " +
                                     J(command).dump() + "\n        args: " + args.dump() +
                                     "\n        env:\n          PMS_ACCESS_TOKEN: \"" + token +
                                     "\"\n        enabled: true\n");
    }
    save(folder / "mcp.json", servers.dump(2));
    save(folder / (sha256Text(token) + ".json"), policy);
}
void harness(const fs::path &folder) {
    auto patch = folder / "web.yml";
    require(!grantStatus(folder).is_null() && fs::exists(patch), "No active grant");
    auto home = dataRoot() / "Harness";
    fs::create_directories(home / "workspace");
#ifdef _WIN32
    auto install = dataRoot().parent_path() / "Programs/DeepSeek Harness";
    if (!fs::exists(install / "DeepSeek Harness.exe") && _wgetenv(L"ProgramFiles"))
        install = fs::path(_wgetenv(L"ProgramFiles")) / "DeepSeek Harness";
    auto exe = install / "DeepSeek Harness.exe";
    if (!fs::exists(exe))
        throw OwnerError("未找到 DeepSeek Harness 桌面版。请安装后重试，或使用生成的 mcp.json。");
    auto cli = install / "resources/app.asar/dsh/node_modules/@deepseek-ai/dsh-desktop-host/lib/cli.js";
    auto args = L"\"" + exe.wstring() + L"\" --expose-internals \"" + cli.wstring() + L"\" web --patch \"" +
                patch.wstring() + L"\" --host 127.0.0.1 --port 0";
    STARTUPINFOW si{sizeof(si)};
    PROCESS_INFORMATION pi{};
    SetEnvironmentVariableW(L"DSH_HOME", home.c_str());
    SetEnvironmentVariableW(L"ELECTRON_RUN_AS_NODE", L"1");
    auto ok = CreateProcessW(exe.c_str(), args.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr,
                             (home / "workspace").c_str(), &si, &pi);
    SetEnvironmentVariableW(L"ELECTRON_RUN_AS_NODE", nullptr);
    require(ok, "Harness unavailable");
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
#else
    for (auto path : {"/opt/homebrew/bin/dsh", "/usr/local/bin/dsh",
                      "/Applications/DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh"}) {
        if (access(path, X_OK) == 0) {
            fs::current_path(home / "workspace");
            spawn({"/usr/bin/env", "DSH_HOME=" + home.string(), path, "web", "--patch", patch.string(),
                   "--host", "127.0.0.1", "--port", "0"});
            return;
        }
    }
    throw OwnerError("找不到 dsh。请安装 Harness CLI 或使用本机生成的 mcp.json。");
#endif
}
} // namespace

fs::path Owner::database() {
    auto prefs = dataRoot() / "preferences.json";
    auto db = dataRoot() / "database/memory.sqlite3";
    if (fs::exists(prefs)) {
        db = filePath(J::parse(readFile(prefs)).at("database"));
        require(db.is_absolute() && fs::is_regular_file(db), "Previous library missing");
    } else if (!fs::exists(db)) {
        Request init;
        init.db = db;
        init.command = "init";
        execute(init);
    }
    return db;
}
J Owner::handle(const string &action, const J &input, const string &filter) {
    auto base = dataRoot() / "connections";
    auto client = input.value("client", "codex");
    require(client == "codex" || client == "deepseek", "Unknown client");
    auto folder = base / client;
    if (action == "status")
        return {{"codex", grantStatus(base / "codex")}, {"deepseek", grantStatus(base / "deepseek")}};
    // Conversational setup uses explicit scopes. Never load or return the owner's catalog here.
    if (action == "connect") {
        require(input.at("mode") == "all" || input.at("mode") == "projects", "Invalid scope");
        auto db = database();
        Request probe;
        probe.command = "init";
        probe.db = db;
        execute(probe);
        grant(folder, db, client, input, J::array());
        return {{"client", client}, {"grant", grantStatus(folder)}};
    }
    if (action == "revoke") {
        revoke(folder, client);
        return {{"revoked", client}};
    }
    if (action == "launch") {
        require(client == "deepseek", "Unknown launcher");
        harness(folder);
        return J::object();
    }
    Request req;
    req.model = programDir() / "model";
    if (action == "list" || action == "grant") {
        J result;
        for (string name : {"codex", "deepseek"})
            result["clients"][name] = grantStatus(base / name);
        J rows = J::array();
        try {
            req.db = database();
            req.command = "catalog";
            rows = J::parse(execute(req)).at("records");
            for (auto &row : rows) {
                auto p = row.at("project").get<string>();
                row["id"] = p + "@" + row.at("id").get<string>();
                if (!filter.empty() && sha256Text(p) == filter)
                    result["filter"] = p;
            }
        } catch (...) {
            if (action == "grant")
                throw;
            result["unavailable"] = true;
        }
        if (action == "grant") {
            grant(folder, req.db, client, input, rows);
            return J::object();
        }
        result["records"] = rows;
        result["database"] = pathText(req.db);
        return result;
    }
    req.db = database();
    Rights rights{[](auto &) { return true; }, [] { return true; }};
    if (action == "correct")
        return mutate(req, model, rights, "correct", input.at("items"));
    if (action == "preview") {
        ticket.clear();
        selected = input.at("items");
        pending = mutate(req, model, rights, "forget", selected);
        ticket = randomKey();
        return {{"confirmation", ticket}, {"records", pending.at("records")}};
    }
    require(action == "delete" && !ticket.empty() && input.at("confirmation") == exchange(ticket, {}),
            "Preview required");
    return mutate(req, model, rights, "forget", selected, pending);
}
} // namespace pms
