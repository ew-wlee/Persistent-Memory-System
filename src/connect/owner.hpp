#pragma once
#include "platform.hpp"
#include "plugin.hpp"
namespace pms {
struct OwnerError : std::runtime_error {
    using runtime_error::runtime_error;
};
std::string readFile(const fs::path &);
class Owner {
    ModelSession model;
    J pending, selected;
    std::string ticket;
    fs::path database();

  public:
    J handle(const std::string &action, const J &input, const std::string &filter);
};
} // namespace pms
