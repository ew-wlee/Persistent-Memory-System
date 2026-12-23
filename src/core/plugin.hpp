#pragma once
#include "extract.hpp"

namespace pms {
// All participants, including the browser, submit the same versioned operations.
// The caller supplies authorization, never an argument inside a tool payload.
struct Rights {
    std::function<bool(const std::string &)> project;
    std::function<bool()> current;
};
J mutate(Request request, ModelSession &model, const Rights &rights, const std::string &action,
         const J &items, const J &approved = nullptr);
} // namespace pms
