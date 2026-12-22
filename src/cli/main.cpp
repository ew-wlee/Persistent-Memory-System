#include "memory.hpp"
#include <windows.h>
#include <iostream>
#include <set>
using namespace std;
using namespace pms;

static const char *usage = R"(PMS 0.6.0 | Windows x64 | local only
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
All commands accept --db FILE and --model DIR. Import defaults to proposed.
Use --confirm only for reviewed records in this specific file.
)";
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
        r.db = wide(r.get("db"));
    else {
        auto home = _wgetenv(L"LOCALAPPDATA");
        if (!home || wstring_view(home).find(L"#!sandbox") != wstring_view::npos)
            throw runtime_error("No persistent LOCALAPPDATA in sandbox. Specify --db explicitly.");
        r.db = fs::path(home) / "PMS" / "database" / "memory.sqlite3";
    }
    wchar_t path[32768];
    if (!GetModuleFileNameW(nullptr, path, 32768))
        throw runtime_error("Cannot locate executable");
    r.model = r.has("model") ? fs::path(wide(r.get("model"))) : fs::path(path).parent_path() / "model";
    r.db = fs::absolute(r.db);
    return r;
}
int wmain(int argc, wchar_t **argv) {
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
    if (argc < 2 || wstring_view(argv[1]) == L"--help") {
        cout << usage;
        return argc < 2 ? 2 : 0;
    }
    try {
        cout << execute(parse(argc, argv)) << '\n';
        return 0;
    } catch (const exception &e) {
        cerr << "PMS: " << e.what() << '\n';
        return 1;
    }
}
