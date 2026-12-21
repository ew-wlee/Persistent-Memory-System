#pragma once
#include <array>
#include <filesystem>
#include <memory>
#include <string>

namespace pms {
namespace fs = std::filesystem;
using Vector = std::array<float, 512>;
std::string utf8(std::wstring_view);
std::wstring wide(std::string_view);
std::string sha256(const fs::path &);
std::string sha256Text(std::string_view);
class Encoder {
    struct Impl;
    std::unique_ptr<Impl> impl;

  public:
    explicit Encoder(const fs::path &);
    ~Encoder();
    Vector encode(const std::string &text);
};
} // namespace pms
