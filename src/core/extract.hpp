#pragma once
#include "store.hpp"
#include <functional>
namespace pms {
struct Candidate {
    std::string body, kind, source, ref;
    J detail;
};
J readInput(const Request &, size_t maxBytes);
J extract(const J &, const std::string &project, const std::function<void(Candidate)> &emit);
bool changeCue(const std::string &text);
std::string sensitivity(const std::string &text);
bool knownKind(const std::string &kind);
void describe(J &detail, const std::string &text, const std::string &kind);
} // namespace pms
