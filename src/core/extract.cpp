#include "extract.hpp"
#include <algorithm>
#include <fstream>
#include <set>

namespace pms {
using namespace std;

J readInput(const Request &r, size_t maxBytes) {
    auto path = filePath(r.get("file"));
    require(fs::is_regular_file(path) && fs::file_size(path) <= maxBytes,
            "Missing or oversized JSON input");
    ifstream f(path, ios::binary);
    auto doc = J::parse(f, nullptr, false);
    require(!doc.is_discarded(), "Invalid JSON input");
    return doc;
}

static string lower(string s) {
    for (char &c : s)
        if (c >= 'A' && c <= 'Z')
            c += 'a' - 'A';
    return s;
}
static bool has(const string &s, initializer_list<string_view> words) {
    for (auto w : words)
        if (s.find(w) != string::npos)
            return true;
    return false;
}
bool knownKind(const string &k) {
    static const set<string> kinds{"profile", "preference", "experience", "goal",
                                   "project", "decision",   "insight",    "state"};
    return kinds.contains(k);
}
bool changeCue(const string &text) {
    return has(lower(text),
               {"改为", "改成", "改用", "不再", "现在", "目前", "纠正", "更正", "取消", "不喜欢", "以前",
                "曾经", "no longer", "instead", "now ", "used to", "changed", "don't like"});
}
string sensitivity(const string &text) {
    auto s = lower(text);
    if (has(s, {"密码", "口令", "私钥", "密钥", "验证码", "password", "api_key", "api key", "apikey",
                "access_token", "bearer ", "sk-", "ghp_", "private key", "secret key"}))
        return "secret";
    int digits = 0;
    for (char c : s) {
        digits = c >= '0' && c <= '9' ? digits + 1 : 0;
        if (digits >= 10)
            return "sensitive";
    }
    return has(s, {"@",          "电话",   "手机号", "住址",    "身份证",       "病历",   "银行卡",
                   "收入",       "工资",   "salary", "address", "diagnosis",    "护照号", "家庭地址",
                   "确诊",       "社保号", "信用卡", "email:",  "phone number", "ssn",    "passport number",
                   "credit card"})
               ? "sensitive"
               : "personal";
}

// Conservative sentence rules: no completion of missing facts and no inference from an assistant turn.
static string classify(const string &s) {
    if (has(s, {"?",
                "？",
                "吗",
                "呢",
                "如果",
                "假如",
                "假设",
                "是否",
                "能否",
                "请帮",
                "帮我",
                "你建议",
                "建议我",
                "你说",
                "你觉得",
                "你认为",
                "例如",
                "比如",
                "他说",
                "她说",
                "ai 说",
                "ai说",
                "有人说",
                "what if",
                "if i ",
                "should i ",
                "can i ",
                "could i ",
                "you suggested",
                "you said",
                "for example",
                "要是",
                "倘若",
                "据说",
                "帮忙",
                "你能",
                "你可以",
                "你要",
                "你帮",
                "你会",
                "你应该",
                "我应该",
                "假定",
                "能不能",
                "could you",
                "would you",
                "can you",
                "please ",
                "i would like you to",
                "i want you to"}))
        return {};
    if (!has(s, {"我", "i ", "i'm ", "my ", "we ", "our ", "现在", "目前", "如今", "已决定", "最终选择"}))
        return {};
    if (has(s, {"我的朋友", "我的同事", "我朋友", "他喜欢", "她喜欢", "他的偏好", "她的偏好", "my friend ",
                "my colleague ", "转述", "原文如下", "助手说", "推荐我"}))
        return {};
    if (has(s, {"我决定", "我们决定", "我选择", "已决定", "最终选择", "决定改", "我改用", "i decided",
                "we decided", "i chose"}))
        return "decision";
    if (has(s, {"我认为", "我发现", "我意识到", "我的理解", "我觉得", "我的经验", "i think", "i learned",
                "i believe", "i realized"}))
        return "insight";
    if (has(s, {"我喜欢", "我现在喜欢", "我现在不喜欢", "我更喜欢",  "我不喜欢",   "我习惯",
                "我通常", "我偏好",     "我的偏好",     "我倾向",    "我希望你",   "我不再喜欢",
                "更喜欢", "偏好",       "习惯用",       "喜欢用",    "不再用",     "i prefer",
                "i like", "i dislike",  "i don't like", "i usually", "i no longer"}))
        return "preference";
    if (has(s, {"我计划", "我的目标", "我希望", "我想成为", "我打算", "我想做", "想做", "想成为",
                "职业方向", "求职方向", "我的理想", "i plan", "my goal", "i want to", "i aim"}))
        return "goal";
    if (has(s, {"我曾", "我做过", "我参与过", "我负责过", "我完成了", "实习过", "我毕业于", "我以前",
                "i worked", "i interned", "i used to", "i graduated"}))
        return "experience";
    if (has(s, {"我的项目", "我们的项目", "我们正在开发", "我在开发", "我负责", "项目名称", "my project",
                "our project", "i am building"}))
        return "project";
    if (has(s, {"我的专业是", "我的专业改为", "我现在的名字是"}))
        return "profile";
    if (has(s, {"我正在", "我目前", "我现在", "我最近", "我在准备", "目前正在", "正在做", "i'm currently",
                "i am currently", "i'm working", "i am working"}))
        return "state";
    if (has(s, {"我叫", "我姓", "我是一", "我是", "我在", "我住", "我的专业", "我的名字", "我就读",
                "my name is", "i live", "i am ", "i'm ", "i study"}))
        return "profile";
    return {};
}
static string period(const string &s, const string &kind) {
    if (has(s, {"曾经", "之前", "以前", "过去", "当时", "used to", "previously", "formerly"}))
        return "historical";
    if (has(s, {"现在", "目前", "当前", "如今", "now ", "currently"}))
        return "current";
    return kind == "state" ? "temporary" : "unspecified";
}
void describe(J &detail, const string &text, const string &kind) {
    detail["time_scope"] = period(lower(text), kind);
    detail["claim"] = kind == "decision"  ? "decision"
                      : kind == "insight" ? "opinion"
                      : kind == "goal"    ? "intent"
                                          : "statement";
    auto risk = sensitivity(text);
    if (risk != "personal" || !detail.contains("sensitivity"))
        detail["sensitivity"] = risk;
    detail["visibility"] = "private";
}
static string keyOf(const J &o) {
    return valid(o.contains("id") && o["id"].is_string() ? o.at("id").get<string>()
                                                         : o.at("conversation_id").get<string>(),
                 400);
}

struct Reader {
    const function<void(Candidate)> &emit;
    int ignored = 0, filtered = 0, secrets = 0, longLines = 0, extracted = 0;

    void sentence(string text, const string &source, const string &ref, const J &when, const string &role,
                  const string &given, const string &until) {
        auto begin = text.find_first_not_of(" \t\r\n");
        if (begin == string::npos)
            return;
        text = text.substr(begin, text.find_last_not_of(" \t\r\n") - begin + 1);
        if (text.size() > 4096 || wide(text).size() > 510) {
            ++longLines;
            return;
        }
        auto risk = sensitivity(text);
        if (risk == "secret") {
            ++secrets;
            return;
        }
        auto s = lower(text);
        auto kind = given.empty() ? classify(s) : given;
        if (kind.empty() || text.starts_with(">") || text.starts_with("\x60") ||
            (given.empty() && has(text, {"“我", "「我", "\"我", "\"I ", "：我", "？", "?"}))) {
            ++filtered;
            return;
        }
        J detail = {{"observed_at", when}, {"role", role}, {"evidence", text}};
        describe(detail, text, kind);
        if (!until.empty())
            detail["valid_until"] = until;
        emit({valid(text), kind, valid(source, 256), valid(ref, 1024), std::move(detail)});
        ++extracted;
    }

    void message(const string &text, const string &source, const string &ref, const J &when,
                 const string &role, const string &given = {}, const string &until = {}) {
        require(when.is_null() || when.is_number() ||
                    (when.is_string() && when.get_ref<const string &>().size() <= 100),
                "Invalid timestamp");
        require(given.empty() || knownKind(given), "Unknown memory kind");
        if (!given.empty()) {
            sentence(text, source, ref, when, role, given, until);
            return;
        }
        // Offsets refer to the original UTF-16 text part, before trimming.
        auto w = wide(text);
        size_t start = 0;
        vector<size_t> cuts;
        bool code = false;
        for (size_t i = 0; i <= w.size(); ++i) {
            wchar_t c = i < w.size() ? w[i] : 0;
            if (w.compare(i, 3, L"\x60\x60\x60") == 0) {
                code = !code;
                cuts.clear();
                i += 2;
                start = i + 1;
                continue;
            }
            if (code)
                continue;
            if (c == L',' || c == L'，') {
                auto tail = wstring_view(w).substr(i + 1);
                while (tail.starts_with(L' '))
                    tail.remove_prefix(1);
                if (tail.starts_with(L"现在") || tail.starts_with(L"目前") || tail.starts_with(L"我") ||
                    tail.starts_with(L"但现在") || tail.starts_with(L"如今") || tail.starts_with(L"I "))
                    cuts.push_back(i);
                continue;
            } else if (c == L'.') {
                if (i + 1 < w.size() && !iswspace(w[i + 1]))
                    continue;
            } else if (c && wstring_view(L"。！？!?；;\r\n").find(c) == wstring_view::npos)
                continue;
            // Check the whole sentence before splitting clauses. A conditional or a question
            // must not lose its qualifier when it contains a comma.
            auto whole = lower(utf8(wstring_view(w).substr(start, i - start)));
            if (c == L'?' || c == L'？' ||
                has(whole, {"如果", "假如",   "假设",   "要是", "倘若", "假定",   "比如",
                            "例如", "你觉得", "你认为", "他说", "她说", "建议我", "是否",
                            "吗",   "呢",     "if ",    "“",    "「",   "\"",     "for example"})) {
                ++filtered;
            } else {
                cuts.push_back(i);
                for (auto end : cuts) {
                    if (end > start)
                        sentence(utf8(wstring_view(w).substr(start, end - start)), source,
                                 ref + "#" + to_string(start), when, role, given, until);
                    start = end + 1;
                }
            }
            cuts.clear();
            start = i + 1;
        }
    }

    void chat(const J &chat) {
        const auto &nodes = chat.at("mapping");
        require(nodes.is_object(), "Invalid ChatGPT mapping");
        string cid = keyOf(chat);
        string id = chat.at("current_node").get<string>();
        require(!id.empty(), "Missing current ChatGPT branch");
        vector<string> branch;
        set<string> visited;
        while (!id.empty()) {
            require(visited.insert(id).second && nodes.contains(id), "Invalid ChatGPT branch");
            branch.push_back(id);
            const auto &parent = nodes.at(id).at("parent");
            id = parent.is_null() ? "" : parent.get<string>();
        }
        for (auto it = branch.rbegin(); it != branch.rend(); ++it) {
            const auto &m = nodes.at(*it).at("message");
            if (m.is_null() || m.at("author").at("role") != "user" ||
                (m.contains("metadata") && m["metadata"].is_object() &&
                 m["metadata"].value("is_visually_hidden_from_conversation", false))) {
                ++ignored;
                continue;
            }
            const auto &c = m.at("content");
            if (!c.contains("parts") || !c.at("parts").is_array() ||
                (c.value("content_type", "text") != "text" && c.at("content_type") != "multimodal_text")) {
                ++ignored;
                continue;
            }
            size_t part = 0;
            for (const auto &p : c.at("parts")) {
                if (p.is_string())
                    message(p.get_ref<const string &>(), "chatgpt", cid + "/" + *it + "/" + to_string(part),
                            m.value("create_time", J(nullptr)), "user");
                ++part;
            }
        }
    }
};

J extract(const J &doc, const string &project, const function<void(Candidate)> &emit) {
    Reader reader{emit};
    if (doc.is_array()) {
        for (const auto &chat : doc)
            reader.chat(chat);
    } else if (doc.contains("mapping")) {
        reader.chat(doc);
    } else {
        require(doc.at("format") == "pms-sources/1" && doc.at("project") == project &&
                    doc.at("records").is_array(),
                "Invalid source format or project");
        for (const auto &x : doc.at("records")) {
            string role = x.at("role");
            if (role != "user" && role != "document" && role != "inference") {
                ++reader.ignored;
                continue;
            }
            auto kind = x.value("kind", "");
            require(role == "user" || !kind.empty(), "Non-user excerpts require an explicit kind");
            reader.message(x.at("text"), x.at("source"), x.at("source_ref"),
                           x.value("observed_at", J(nullptr)), role, kind, x.value("valid_until", ""));
        }
    }
    return {{"extracted", reader.extracted},
            {"ignored_messages", reader.ignored},
            {"filtered", reader.filtered},
            {"skipped_secrets", reader.secrets},
            {"oversized", reader.longLines}};
}
} // namespace pms
