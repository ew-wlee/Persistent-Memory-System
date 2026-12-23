#pragma once
#include "embedding.hpp"
#include <stdexcept>
#include <vector>
#ifdef _WIN32
#include <windows.h>
#include <bcrypt.h>
#include <shellapi.h>
#else
#include <mach-o/dyld.h>
#include <spawn.h>
#include <csignal>
#include <fcntl.h>
#include <unistd.h>
#include <sys/wait.h>
extern char **environ;
#endif

namespace pms {
inline fs::path programDir() {
#ifdef _WIN32
    wchar_t buffer[32768];
    auto n = GetModuleFileNameW(nullptr, buffer, 32768);
    if (n && n < 32768)
        return fs::path(buffer).parent_path();
#else
    uint32_t n = 0;
    _NSGetExecutablePath(nullptr, &n);
    std::vector<char> buffer(n);
    if (!_NSGetExecutablePath(buffer.data(), &n))
        return fs::canonical(buffer.data()).parent_path();
#endif
    throw std::runtime_error("Cannot locate executable");
}
inline fs::path dataRoot() {
#ifdef _WIN32
    auto home = _wgetenv(L"LOCALAPPDATA");
    if (home && std::wstring_view(home).find(L"#!sandbox") == std::wstring_view::npos)
        return fs::path(home) / "PMS";
#else
    auto home = getenv("HOME");
    if (home && *home == '/')
        return fs::path(home) / "Library/Application Support/PMS";
#endif
    throw std::runtime_error("No persistent user directory. Specify --db explicitly.");
}
inline auto pid() {
#ifdef _WIN32
    return GetCurrentProcessId();
#else
    return getpid();
#endif
}
inline std::string randomKey() {
    unsigned char bytes[32];
#ifdef _WIN32
    if (BCryptGenRandom(nullptr, bytes, sizeof bytes, BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0)
        throw std::runtime_error("Random generator unavailable");
#else
    arc4random_buf(bytes, sizeof bytes);
#endif
    std::string key;
    for (auto b : bytes)
        for (int x : {b >> 4, b & 15})
            key += "0123456789abcdef"[x];
    return key;
}
#ifndef _WIN32
// No shell interpolation or inherited MCP streams.
inline void spawn(const std::vector<std::string> &args, bool wait = false) {
    std::vector<char *> argv;
    for (auto &a : args)
        argv.push_back(const_cast<char *>(a.c_str()));
    argv.push_back(nullptr);
    pid_t child;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    for (int i = 0; i < 3; ++i)
        posix_spawn_file_actions_addopen(&actions, i, "/dev/null", i ? O_WRONLY : O_RDONLY, 0);
    int rc = posix_spawn(&child, argv.front(), &actions, nullptr, argv.data(), environ);
    posix_spawn_file_actions_destroy(&actions);
    int status;
    if (rc || (wait && (waitpid(child, &status, 0) < 0 || status)))
        throw std::runtime_error("Cannot launch");
}
#endif
inline void openManager(const std::string &project) {
#ifdef _WIN32
    auto exe = programDir() / "pms-connect.exe";
    auto args = L"--project " + wide(sha256Text(project));
    if (reinterpret_cast<INT_PTR>(
            ShellExecuteW(nullptr, L"open", exe.c_str(), args.c_str(), nullptr, SW_HIDE)) <= 32)
        throw std::runtime_error("Cannot open PMS");
#else
    signal(SIGCHLD, SIG_IGN);
    spawn({(programDir() / "pms-connect").string(), "--project", sha256Text(project)});
#endif
}
} // namespace pms

#ifndef _WIN32
inline int runWide(int argc, char **argv, int (*entry)(int, wchar_t **)) {
    std::vector<std::wstring> values;
    std::vector<wchar_t *> args;
    for (int i = 0; i < argc; ++i)
        values.push_back(pms::wide(argv[i]));
    for (auto &value : values)
        args.push_back(value.data());
    args.push_back(nullptr);
    return entry(argc, args.data());
}
#define PMS_ENTRY(name)                                                                                      \
    int main(int n, char **a) { return runWide(n, a, name); }
#else
#define PMS_ENTRY(name)
#endif
