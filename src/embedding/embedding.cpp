#include "embedding.hpp"
#include <windows.h>
#include <bcrypt.h>
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <sstream>
#include <stdexcept>
#include <unordered_map>
#include <vector>

namespace pms {
using namespace std;
string utf8(wstring_view s) {
    if (s.empty())
        return {};
    int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, s.data(), s.size(), nullptr, 0, nullptr,
                                nullptr);
    if (!n)
        throw runtime_error("Invalid Unicode");
    string r(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, s.data(), s.size(), r.data(), n, nullptr, nullptr);
    return r;
}
wstring wide(string_view s) {
    if (s.empty())
        return {};
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), s.size(), nullptr, 0);
    if (!n)
        throw runtime_error("Invalid UTF-8");
    wstring r(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), s.size(), r.data(), n);
    return r;
}

static string digest(istream &f) {
    BCRYPT_ALG_HANDLE alg{};
    BCRYPT_HASH_HANDLE hash{};
    struct Cleanup {
        BCRYPT_ALG_HANDLE &a;
        BCRYPT_HASH_HANDLE &h;
        ~Cleanup() {
            if (h)
                BCryptDestroyHash(h);
            if (a)
                BCryptCloseAlgorithmProvider(a, 0);
        }
    } cleanup{alg, hash};
    auto check = [](NTSTATUS r) {
        if (r < 0)
            throw runtime_error("SHA256 failed");
    };
    check(BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0));
    check(BCryptCreateHash(alg, &hash, nullptr, 0, nullptr, 0, 0));
    vector<unsigned char> buf(16 * 1024);
    while (f.read((char *)buf.data(), buf.size()) || f.gcount())
        check(BCryptHashData(hash, buf.data(), f.gcount(), 0));
    if (!f.eof())
        throw runtime_error("File read failed");
    unsigned char bytes[32];
    check(BCryptFinishHash(hash, bytes, sizeof(bytes), 0));
    string out;
    for (auto b : bytes)
        for (int x : {b >> 4, b & 15})
            out += "0123456789abcdef"[x];
    return out;
}

string sha256(const fs::path &path) {
    ifstream f(path, ios::binary);
    if (!f)
        throw runtime_error("Cannot open " + utf8(path.wstring()));
    return digest(f);
}

string sha256Text(string_view value) {
    istringstream input{string(value)};
    return digest(input);
}

// This checkpoint uses cased BERT WordPiece. Split Han and punctuation before longest-match lookup.
struct Tokenizer {
    unordered_map<wstring, int64_t> vocab;
    explicit Tokenizer(const fs::path &p) {
        ifstream f(p);
        int i = 0;
        for (string line; getline(f, line);)
            vocab.emplace(wide(line), i++);
        if (i != 21128 || vocab.at(L"[CLS]") != 101 || vocab.at(L"[SEP]") != 102)
            throw runtime_error("Incompatible WordPiece vocabulary");
    }
    void split(wstring_view word, vector<int64_t> &ids) const {
        if (word.size() > 100) {
            ids.push_back(100);
            return;
        }
        auto base = ids.size();
        for (size_t i = 0; i < word.size();) {
            auto j = word.size();
            for (; j > i; --j) {
                auto it = vocab.find((i ? L"##" : L"") + wstring(word.substr(i, j - i)));
                if (it != vocab.end()) {
                    ids.push_back(it->second);
                    break;
                }
            }
            if (i == j) {
                ids.resize(base);
                ids.push_back(100);
                return;
            }
            i = j;
        }
    }
    vector<int64_t> operator()(const string &text) const {
        vector<int64_t> ids{101};
        wstring word;
        auto flush = [&] {
            split(word, ids);
            word.clear();
        };
        auto input = wide(text);
        for (size_t i = 0; i < input.size(); i++) {
            wchar_t c = input[i];
            if (c >= 0xd800 && c <= 0xdbff) {
                flush();
                ids.push_back(100);
                ++i;
                continue;
            }
            WORD t = 0;
            GetStringTypeW(CT_CTYPE1, &c, 1, &t);
            if (t & C1_SPACE) {
                flush();
                continue;
            }
            if ((t & C1_CNTRL) || c == 0xfffd || c == 0x200b || c == 0xfeff)
                continue;
            if ((c >= 0x3400 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff) || (t & C1_PUNCT) ||
                (c < 128 && ispunct((unsigned char)c))) {
                flush();
                split(wstring_view(&c, 1), ids);
            } else
                word += c;
        }
        flush();
        if (ids.size() == 1)
            throw runtime_error("Empty token sequence");
        if (ids.size() > 511)
            throw runtime_error("Split input into memories of at most 510 tokens");
        ids.push_back(102);
        return ids;
    }
};

struct Encoder::Impl {
    Tokenizer tok;
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "pms"};
    Ort::Session session{nullptr};
    vector<string> inputs;
    string output;
    explicit Impl(const fs::path &dir) : tok(dir / "vocab.txt") {
        Ort::SessionOptions opt;
        opt.SetIntraOpNumThreads(2);
        opt.SetInterOpNumThreads(1);
        env.DisableTelemetryEvents();
        session = Ort::Session(env, (dir / "model.onnx").c_str(), opt);
        Ort::AllocatorWithDefaultOptions allocator;
        for (size_t i = 0; i < session.GetInputCount(); ++i)
            inputs.emplace_back(session.GetInputNameAllocated(i, allocator).get());
        output = session.GetOutputNameAllocated(0, allocator).get();
    }
    Vector run(const string &text) {
        auto ids = tok(text);
        vector<int64_t> mask(ids.size(), 1), types(ids.size(), 0);
        int64_t shape[2] = {1, (int64_t)ids.size()};
        auto mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        vector<Ort::Value> args;
        vector<const char *> names;
        for (auto &name : inputs) {
            names.push_back(name.c_str());
            if (name != "input_ids" && name != "attention_mask" && name != "token_type_ids")
                throw runtime_error("Unexpected ONNX input: " + name);
            auto &data = name == "input_ids" ? ids : name == "attention_mask" ? mask : types;
            args.emplace_back(Ort::Value::CreateTensor<int64_t>(mem, data.data(), data.size(), shape, 2));
        }
        const char *key = output.c_str();
        auto out = session.Run(Ort::RunOptions{nullptr}, names.data(), args.data(), args.size(), &key, 1);
        auto info = out[0].GetTensorTypeAndShapeInfo();
        auto dims = info.GetShape();
        if (dims.size() != 3 || dims[0] != 1 || dims[1] != shape[1] || dims[2] != 512 ||
            info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT)
            throw runtime_error("Expected [1,tokens,512] float CLS embeddings");
        Vector v;
        copy_n(out[0].GetTensorData<float>(), v.size(), v.begin());
        double norm = 0;
        for (float x : v)
            norm += double(x) * x;
        if (!isfinite(norm) || norm < 1e-12)
            throw runtime_error("Invalid embedding");
        for (float &x : v)
            x /= sqrt(norm);
        return v;
    }
};
Encoder::Encoder(const fs::path &p) : impl(make_unique<Impl>(p)) {}
Encoder::~Encoder() = default;
Vector Encoder::encode(const string &text) { return impl->run(text); }
} // namespace pms
