#pragma once
#include "embedding.hpp"
#include <map>
namespace pms {
struct Request {
    std::string command;
    std::map<std::string, std::string> args;
    fs::path db, model;
    std::string get(const std::string &key, std::string fallback = {}) const {
        auto it = args.find(key);
        return it == args.end() ? fallback : it->second;
    }
    bool has(const std::string &key) const { return args.contains(key); }
};
std::string execute(const Request &);
} // namespace pms
