#pragma once
#include "embedding.hpp"
#include <map>
#include <optional>
namespace pms {
struct Pin {
    int revision;
    std::string digest;
};
using Pins = std::map<std::string, Pin>;
struct Request {
    std::string command;
    std::map<std::string, std::string> args;
    fs::path db, model;
    // Only set by the access adapter, never parsed from CLI or tool arguments.
    std::optional<Pins> grants;
    std::string get(const std::string &key, std::string fallback = {}) const {
        auto it = args.find(key);
        return it == args.end() ? fallback : it->second;
    }
    bool has(const std::string &key) const { return args.contains(key); }
};
// Single-threaded server lifetime. Only model weights survive a tool call.
struct ModelSession {
    fs::path directory;
    std::unique_ptr<Encoder> encoder;
};
std::string execute(const Request &, ModelSession *session = nullptr);
} // namespace pms
