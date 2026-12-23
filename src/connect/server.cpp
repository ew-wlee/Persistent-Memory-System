#include <httplib.h>
#include "owner.hpp"
#include <iostream>
#include <mutex>
#include <thread>
#include <atomic>
#ifndef _WIN32
#include <sys/stat.h>
#endif

using namespace pms;
using namespace std;

static int serve(int argc, wchar_t **argv) try {
    bool pipe = argc == 2 && wstring_view(argv[1]) == L"--print-url";
    string filter;
    if (argc == 3 && wstring_view(argv[1]) == L"--project")
        filter = utf8(argv[2]);
    else if (!pipe && argc != 1)
        return 2;
#ifndef _WIN32
    umask(0077);
    unsetenv("PMS_ACCESS_TOKEN");
    signal(SIGCHLD, SIG_DFL);
#else
    SetEnvironmentVariableW(L"PMS_ACCESS_TOKEN", nullptr);
#endif
    Owner owner;
    auto html = readFile(programDir() / "index.html");
    httplib::Server server;
    server.new_task_queue = [] { return new httplib::ThreadPool(3); };
    server.set_payload_max_length(4 * 1024 * 1024);
    server.set_read_timeout(4);
    server.set_write_timeout(4);
    server.set_keep_alive_max_count(1);
    server.set_default_headers(
        {{"Cache-Control", "no-store"},
         {"Referrer-Policy", "no-referrer"},
         {"X-Content-Type-Options", "nosniff"},
         {"X-Frame-Options", "DENY"},
         {"Content-Security-Policy",
          "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; "
          "frame-ancestors 'none'; base-uri 'none'; form-action 'none'"}});
    auto port = server.bind_to_any_port("127.0.0.1");
    require(port > 0, "Cannot bind");
    string host = "127.0.0.1:" + to_string(port), origin = "http://" + host, key = randomKey();
    auto expires = chrono::steady_clock::now() + chrono::minutes(15);
    mutex gate;
    atomic<bool> closed = false;
    server.Get("/", [&](const httplib::Request &req, httplib::Response &res) {
        if (req.get_header_value("Host") != host || closed)
            res.status = 403;
        else
            res.set_content(html, "text/html; charset=utf-8");
    });
    server.Post("/api", [&](const httplib::Request &req, httplib::Response &res) {
        lock_guard lock(gate);
        if (closed || chrono::steady_clock::now() >= expires || req.get_header_value("Host") != host ||
            req.get_header_value("Origin") != origin || req.get_header_value("X-PMS") != key) {
            res.status = 403;
            return;
        }
        try {
            auto input = J::parse(req.body);
            auto action = input.at("action").get<string>();
            J out;
            if (action == "close") {
                closed = true;
                out = {{"closed", true}};
            } else {
                out = owner.handle(action, input, filter);
                filter.clear();
            }
            res.set_content(out.dump(), "application/json");
        } catch (const OwnerError &e) {
            res.status = 409;
            res.set_content(J{{"error", e.what()}}.dump(), "application/json");
        } catch (...) {
            res.status = 400;
            res.set_content(R"({"error":"操作未完成，请刷新并检查版本、权限或本机设置。"})",
                            "application/json");
        }
    });
    auto url = origin + "/#" + key;
    if (pipe)
        cout << url << endl;
    else {
#ifdef _WIN32
        require(reinterpret_cast<INT_PTR>(
                    ShellExecuteW(nullptr, L"open", wide(url).c_str(), nullptr, nullptr, SW_SHOW)) > 32,
                "Cannot open browser");
#else
        spawn({"/usr/bin/open", url}, true);
#endif
    }
    thread timer([&] {
        while (!closed && chrono::steady_clock::now() < expires)
            this_thread::sleep_for(chrono::milliseconds(150));
        closed = true;
        server.stop();
    });
    bool ok = server.listen_after_bind();
    closed = true;
    timer.join();
    return ok ? 0 : 1;
} catch (...) {
#ifdef _WIN32
    MessageBoxW(nullptr, L"无法打开本机页面。请检查安装文件及当前账户权限。", L"PMS", MB_ICONERROR);
#else
    cerr << "PMS: cannot open local session.\n";
#endif
    return 1;
}
#ifdef _WIN32
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    int argc = 0;
    auto argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    auto status = serve(argc, argv);
    LocalFree(argv);
    return status;
}
#else
PMS_ENTRY(serve)
#endif
