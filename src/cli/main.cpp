#include "memory.hpp"
#include "platform.hpp"
#include "owner.hpp"
#include <sstream>
#ifndef _WIN32
#include <sys/stat.h>
#endif
#include <iostream>
#include <set>
using namespace std;
using namespace pms;

static const char *usage = R"(PMS 1.0.0 | Windows x64 / macOS arm64 | local only
pms connections
pms connect --client codex|deepseek --scope all|projects [--projects A,B] --hours N [--write] --yes
pms disconnect --client codex|deepseek --yes
pms harness
pms open
Storage commands:
pms init [--db FILE]
pms catalog [--db FILE]
pms ingest --project P --file conversations.json [--manual]
pms migrate --file snapshot.json [--sources additional.json] --yes
pms manage --project P
pms read --project P --id ID
pms rectify --project P --text "把「旧表述」改为「新表述」" --yes
pms review --project P [--limit 50] [--offset 0] [--id ID]
pms decide --project P --file decisions.json --yes
pms import --project P --file HANDOFF [--confirm ID@REV,ID@REV]
pms search --project P --query TEXT [--mode hybrid|vector|exact] [--limit 3]
pms context --project P --query TASK [--include-pending] [--limit 3]
pms correct --project P --id ID --revision N --text TEXT --yes
pms forget --project P --id ID --revision N --yes
pms reindex --yes
pms benchmark --project P --query TEXT [--runs 30]
Storage commands accept --db FILE and --model DIR. Import defaults to proposed.
Use --confirm only for reviewed records in this specific file.
)";
// Local owner commands are intentionally outside the MCP tool surface.
static J connection(int argc, wchar_t **argv) {
    string command = utf8(argv[1]);
    Owner owner;
#ifndef _WIN32
    umask(0077);
#endif
    if (command == "connections" && argc == 2)
        return owner.handle("status", J::object(), "");
    if (command == "open" && argc == 2) {
        openManager("");
        return {{"opened", true}};
    }
    if (command == "harness" && argc == 2)
        return owner.handle("launch", {{"client", "deepseek"}}, "");
    bool connect = command == "connect";
    require(connect || command == "disconnect", "Unexpected arguments");
    set<string> allowed{"--client", "--yes"};
    if (connect)
        allowed.insert({"--scope", "--projects", "--hours", "--write"});
    map<string,string> options;
    for (int i = 2; i < argc; ++i) {
        string key = utf8(argv[i]);
        require(allowed.erase(key) == 1, "Unexpected or duplicate option");
        if (key == "--yes" || key == "--write")
            options[key] = "true";
        else {
            require(++i < argc && !wstring_view(argv[i]).starts_with(L"--"), "Missing value");
            options[key] = utf8(argv[i]);
        }
    }
    require(options.contains("--yes") && options.contains("--client"), "Client and explicit consent required");
    J input = {{"client", options.at("--client")}};
    if (!connect)
        return owner.handle("revoke", input, "");
    auto scope = options["--scope"];
    require(scope == "all" || scope == "projects", "Select all or projects");
    require((scope == "projects") == options.contains("--projects"), "Check project selection");
    input["mode"] = scope;
    input["hours"] = positive(options["--hours"], 2160);
    input["write"] = options.contains("--write");
    if (scope == "projects") {
        auto names = options.at("--projects");
        require(!names.empty() && names.back() != ',', "Missing project");
        istringstream projects(names);
        for (string name; getline(projects, name, ',');)
            input["projects"].push_back(identifier(name));
    }
    return owner.handle("connect", input, "");
}
static Request parse(int argc, wchar_t **argv) {
    Request r;
    r.command = utf8(argv[1]);
    map<string, set<string>> keys{{"init", {}},
                                  {"catalog", {}},
                                  {"ingest", {"project", "file", "manual"}},
                                  {"migrate", {"file", "sources", "yes"}},
                                  {"manage", {"project"}},
                                  {"read", {"project", "id"}},
                                  {"rectify", {"project", "text", "yes"}},
                                  {"review", {"project", "limit", "offset", "id"}},
                                  {"decide", {"project", "file", "yes"}},
                                  {"import", {"project", "file", "confirm"}},
                                  {"search", {"project", "query", "mode", "limit"}},
                                  {"context", {"project", "query", "limit", "include-pending"}},
                                  {"correct", {"project", "id", "revision", "text", "yes"}},
                                  {"forget", {"project", "id", "revision", "yes"}},
                                  {"reindex", {"yes"}},
                                  {"benchmark", {"project", "query", "runs"}}};
    if (!keys.contains(r.command))
        throw runtime_error("Unknown command. See pms --help");
    auto allowed = keys.at(r.command);
    allowed.insert("db");
    allowed.insert("model");
    for (int i = 2; i < argc; i++) {
        string s = utf8(argv[i]);
        if (!s.starts_with("--"))
            throw runtime_error("Expected --option");
        string k = s.substr(2);
        if (!allowed.contains(k) || r.has(k))
            throw runtime_error("Unexpected or duplicate option: " + k);
        bool flag = k == "yes" || k == "include-pending" || k == "manual";
        if (!flag && (++i >= argc || wstring_view(argv[i]).starts_with(L"--")))
            throw runtime_error("Missing value for " + s);
        r.args[k] = flag ? "true" : utf8(argv[i]);
        if (r.args[k].empty())
            throw runtime_error("Empty option: " + k);
    }
    for (auto k : {"project", "file", "id", "revision", "text", "yes", "query"})
        if (allowed.contains(k) && !r.has(k) && !(r.command == "review" && string_view(k) == "id"))
            throw runtime_error(string("Required: --") + k);
    if (r.has("db"))
        r.db = filePath(r.get("db"));
    else
        r.db = dataRoot() / "database" / "memory.sqlite3";
    r.model = r.has("model") ? filePath(r.get("model")) : programDir() / "model";
    r.db = fs::absolute(r.db);
    return r;
}
int wmain(int argc, wchar_t **argv) {
#ifdef _WIN32
    struct Console {
        UINT previous = GetConsoleOutputCP();
        Console() {
            if (previous)
                SetConsoleOutputCP(CP_UTF8);
        }
        ~Console() {
            if (previous) {
                cout.flush();
                cerr.flush();
                SetConsoleOutputCP(previous);
            }
        }
    } console;
#endif
    if (argc < 2 || wstring_view(argv[1]) == L"--help") {
        cout << usage;
        return argc < 2 ? 2 : 0;
    }
    try {
        static const set<string> local{"connect","disconnect","connections","open","harness"};
        if (local.contains(utf8(argv[1])))
            cout << connection(argc, argv).dump() << '\n';
        else
            cout << execute(parse(argc, argv)) << '\n';
        return 0;
    } catch (const exception &e) {
        cerr << "PMS: " << e.what() << '\n';
        return 1;
    }
}

PMS_ENTRY(wmain)
