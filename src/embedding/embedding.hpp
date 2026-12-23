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
inline fs::path filePath(const std::string &s) {
#ifdef _WIN32
    return wide(s);
#else
    return s;
#endif
}
inline std::string pathText(const fs::path &p) {
#ifdef _WIN32
    return utf8(p.native());
#else
    return p.native();
#endif
}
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
