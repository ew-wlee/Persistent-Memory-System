#include "extract.hpp"
#include <algorithm>
#include <set>

namespace pms {
using namespace std;

// Only compare mutually exclusive assertions. Nearest neighbours can be complementary.
struct Topic {
    string key, question;
    vector<string> anchors, cues;
};
static const vector<Topic> topics{
    {"career",
     "目前主要的求职方向是什么？",
     {"我的主要求职方向是", "我的求职方向是", "我的职业方向是", "我的职业方向改为", "我的求职方向改为",
      "我现在的职业方向是"},
     {"求职", "职业方向", "职业规划", "找工作", "岗位推荐"}},
    {"name",
     "现在应该怎么称呼你？",
     {"我叫", "我的名字是", "我的名字改为"},
     {"姓名", "名字", "怎么称呼", "我叫"}},
    {"major", "你目前的专业是什么？", {"我的专业是", "我的专业改为"}, {"专业", "主修"}},
    {"language",
     "你希望我用什么语言回答？",
     {"我希望你用", "我偏好的回答语言是", "我的回答语言改为"},
     {"回答语言", "用什么语言", "语言偏好"}}};

static string stripDate(const string &text) {
    if (text.starts_with("截至 ")) {
        auto pos = text.find("，");
        if (pos != string::npos && pos < 36)
            return text.substr(pos + string("，").size());
    }
    return text;
}
static string assertion(const string &body, const Topic &topic) {
    auto text = stripDate(body);
    for (const auto &a : topic.anchors) {
        if (!text.starts_with(a))
            continue;
        auto part = wide(text.substr(a.size()));
        part = part.substr(0, part.find_first_of(L"，。！？,;；\n"));
        if (topic.key == "language" && a == "我希望你用") {
            if (!part.ends_with(L"回答"))
                continue;
            part.resize(part.size() - 2);
        }
        if (part.empty() || part.size() > 40)
            continue;
        return utf8(part);
    }
    return "";
}
static pair<string, string> preference(const string &text) {
    for (string prefix : {"我不再喜欢", "我不喜欢", "我喜欢", "我现在喜欢", "我现在不喜欢"}) {
        if (!text.starts_with(prefix))
            continue;
        string object = text.substr(prefix.size());
        auto w = wide(object);
        if (w.ends_with(L"。"))
            w.pop_back();
        if (w.empty() || w.size() > 40 || w.find_first_of(L"。，,；;但") != wstring::npos)
            break;
        return {"preference-" + sha256Text(utf8(w)),
                prefix.find("不") != string::npos ? "negative" : "positive"};
    }
    return {};
}
string topicOf(const string &text) {
    for (const auto &t : topics)
        if (!assertion(text, t).empty())
            return t.key;
    return preference(text).first;
}
static string valueOf(const string &text, const string &topic) {
    for (const auto &t : topics)
        if (t.key == topic)
            return assertion(text, t);
    return preference(text).second;
}
static string timestamp(Db &db, const J &when) {
    if (when.is_null())
        return "";
    auto q = db.sql(when.is_number() ? "SELECT strftime('%Y-%m-%dT%H:%M:%fZ',?,'unixepoch')"
                                     : "SELECT strftime('%Y-%m-%dT%H:%M:%fZ',?)");
    q.bind(1, when.is_number() ? when.dump() : when.get<string>()).next();
    require(!q.text().empty(), "Invalid observation time");
    return q.text();
}
static string now(Db &db) {
    auto q = db.sql("SELECT strftime('%Y-%m-%dT%H:%M:%fZ','now')");
    q.next();
    return q.text();
}
static void setExpiry(Db &db, J &d, const string &body, const string &kind, const string &base) {
    if (d.contains("valid_until"))
        return;
    string interval;
    if (body.find("今天") != string::npos || body.find("今日") != string::npos ||
        body.find("today") != string::npos)
        interval = "+0 days";
    else if (body.find("本周") != string::npos || body.find("这周") != string::npos)
        interval = "weekday 0";
    else if (kind == "state" || body.find("临时") != string::npos)
        interval = "+6 days";
    else if (kind == "goal" && body.size() > 4 && body.find_first_not_of("0123456789") == 4 &&
             (body.substr(4).starts_with(" 年底") || body.substr(4).starts_with("年底"))) {
        d["valid_until"] = body.substr(0, 4) + "-12-31";
        d["expiry_rule"] = "year_end";
        return;
    }
    if (interval.empty())
        return;
    auto q = db.sql("SELECT date(?,?)");
    q.bind(1, base).bind(2, interval).next();
    d["valid_until"] = q.text();
    d["expiry_rule"] = interval;
}

void correctedDetail(Db &db, J &d, const string &body, const string &kind) {
    // Evidence, stale deadlines and confidence belong to the old revision.
    auto topic = topicOf(body);
    if (topic.empty())
        topic = d.value("topic", "");
    auto time = now(db);
    d = {{"use", "eligible"}, {"basis", "user_correction"}, {"confidence", 1.0},
         {"edited", true},    {"observed_at", time},        {"policy", 1}};
    describe(d, body, kind);
    if (!topic.empty())
        d["topic"] = topic;
    setExpiry(db, d, body, kind, time);
}

bool Store::reinforce(Id pk, const J &detail, const string &source, const string &ref) {
    if (detail.value("basis", "") != "user_statement" || detail.value("use", "") != "eligible")
        return false;
    auto d = detail;
    auto fingerprint = sha256Text(J::array({source, ref}).dump());
    auto &seen = d["observations"];
    if (seen.size() >= 5 || find(seen.begin(), seen.end(), fingerprint) != seen.end())
        return false;
    seen.push_back(fingerprint);
    d["support"] = seen.size();
    d["confidence"] = min(0.98, 0.90 + 0.02 * (seen.size() - 1));
    setDetail(db, pk, d);
    return true;
}

void Store::resolveTopic(const string &topic, const string &except) {
    if (topic.empty())
        return;
    auto q = db.sql("SELECT id,pk,status FROM memories WHERE project=? AND id<>? AND "
                    "json_extract(detail,'$.topic')=? AND (status='active' OR "
                    "(status='proposed' AND json_extract(detail,'$.use')='conflict'))");
    q.bind(1, project).bind(2, except).bind(3, topic);
    vector<pair<string, Id>> targets;
    while (q.next())
        targets.emplace_back(q.text(), q.number(1));
    for (auto &[id, pk] : targets) {
        retire(id, latest(id) + 1);
        db.sql("UPDATE memories SET status='superseded',detail=json_set(detail,'$.use','outdated') WHERE "
               "pk=?")
            .bind(1, pk)
            .run();
    }
}

// Trusted migration sources denote the provenance of a summary, never human approval.
J Store::applyPolicy(const string &id, Id rev) {
    auto q = db.sql("SELECT pk,kind,body,source,ref,detail,created FROM memories WHERE project=? AND id=? "
                    "AND revision=? AND status='proposed'");
    require(q.bind(1, project).bind(2, id).bind(3, rev).next() && latest(id) == rev, "Stale proposal");
    auto pk = q.number();
    auto kind = q.text(1), body = q.text(2), source = q.text(3), ref = q.text(4);
    J d = q.text(5).empty() ? J::object() : J::parse(q.text(5));
    require(!d.contains("use") && !d.contains("edited"), "Already managed or edited");
    describe(d, body, kind);
    string basis = "unverified";
    double score = 0.35;
    string role = d.value("role", "");
    if (role == "inference" || source == "chatgpt_memory_summary" || source == "inference" ||
        source == "model") {
        basis = "inference";
        score = 0.45;
    } else if (role == "user") {
        basis = "user_statement";
        score = 0.90;
        d["observations"] = J::array({sha256Text(J::array({source, ref}).dump())});
        d["support"] = 1;
    } else if (role == "document" || source == "user_resume") {
        basis = "reported_document";
        score = 0.80;
    } else if (source == "user_correction") {
        basis = "reported_correction";
        score = 0.95;
    } else if (source == "chatgpt_user_message" || source == "cursor_user_message" ||
               source == "user_project_discussion") {
        basis = "user_message_summary";
        score = 0.82;
    } else if (source == "project_evidence") {
        basis = "project_snapshot";
        score = 0.60;
    }
    d["policy"] = 1;
    d["basis"] = basis;
    d["confidence"] = score;
    string time = timestamp(db, d.value("observed_at", J(nullptr)));
    auto today = now(db);
    setExpiry(db, d, body, kind, time.empty() ? q.text(6) : time);
    validateDate(db, d);
    string use = score >= 0.75 ? "eligible" : "restricted";
    auto stale = db.sql("SELECT 1 FROM memories WHERE project=? AND status='superseded' "
                        "AND instr(?,json_extract(detail,'$.corrected_phrase'))>0 LIMIT 1");
    if (stale.bind(1, project).bind(2, body).next())
        use = "outdated";
    if (d.at("sensitivity") != "personal" || sensitivity(ref) == "secret" || time > today)
        use = "restricted";
    if (d.contains("valid_until") && d["valid_until"].get<string>() < today.substr(0, 10))
        use = "expired";
    auto topic = topicOf(body);
    if (!topic.empty() && use == "eligible" && d["time_scope"] != "historical") {
        d["topic"] = topic;
        auto prev = db.sql("SELECT pk,body,detail,id,status FROM memories WHERE project=? AND id<>? AND "
                           "json_extract(detail,'$.topic')=? AND (status='active' OR "
                           "(status='proposed' AND json_extract(detail,'$.use')='conflict')) "
                           "AND coalesce(json_extract(detail,'$.valid_until'),'9999-12-31')>=date('now')");
        prev.bind(1, project).bind(2, id).bind(3, topic);
        bool conflict = false;
        bool newer = false;
        while (prev.next()) {
            auto old = J::parse(prev.text(2));
            if (prev.text(4) == "active" && valueOf(body, topic) == valueOf(prev.text(1), topic))
                continue;
            string before = timestamp(db, old.value("observed_at", J(nullptr)));
            bool later = !time.empty() && !before.empty() && time > before;
            bool explicitChange = body.starts_with("我不再喜欢") || body.starts_with("我现在") ||
                                  body.find("改为") != string::npos;
            if ((old.value("basis", "") == "user_correction" &&
                 !(later && role == "user" && explicitChange)) ||
                (!time.empty() && !before.empty() && time < before)) {
                use = "outdated";
                break;
            }
            if (role == "user" && (later || (explicitChange && before.empty())))
                newer = true;
            else
                conflict = true;
        }
        if (use == "eligible" && conflict) {
            use = "conflict";
            // Silence every competing answer until an explicit correction or later dated statement.
            auto all = db.sql("SELECT id,pk FROM memories WHERE project=? AND status='active' AND "
                              "json_extract(detail,'$.topic')=?");
            all.bind(1, project).bind(2, topic);
            vector<pair<string, Id>> active;
            while (all.next())
                active.emplace_back(all.text(), all.number(1));
            for (auto &[other, row] : active) {
                retire(other, latest(other) + 1);
                db.sql("UPDATE memories SET status='proposed',detail=json_set(detail,'$.use','conflict') "
                       "WHERE pk=?")
                    .bind(1, row)
                    .run();
            }
        } else if (use == "eligible" && newer)
            resolveTopic(topic, id);
    }
    d["use"] = use;
    setDetail(db, pk, d);
    if (use == "eligible") {
        auto previous = retire(id, rev);
        db.sql("UPDATE memories SET status='active',confirmed_by='policy:v1',supersedes=nullif(?,0) WHERE "
               "pk=?")
            .bind(1, previous)
            .bind(2, pk)
            .run();
        indexRow(pk, project, body);
    }
    return {{"id", id}, {"revision", rev}, {"use", use}, {"basis", basis}, {"confidence", score}};
}

void Store::clarify(J &out, const string &query) {
    for (const auto &t : topics) {
        if (none_of(t.cues.begin(), t.cues.end(),
                    [&](auto &cue) { return query.find(cue) != string::npos; }))
            continue;
        auto q = db.sql("SELECT count(*) FROM entries WHERE project=? AND status='proposed' AND "
                        "json_extract(detail,'$.topic')=? AND json_extract(detail,'$.use')='conflict' "
                        "AND coalesce(json_extract(detail,'$.valid_until'),'9999-12-31')>=date('now')");
        q.bind(1, project).bind(2, t.key).next();
        if (q.number() > 0) {
            out["clarification"] = {{"topic", t.key}, {"question", t.question}};
            return;
        }
    }
}

// A later statement in the same batch can change an earlier decision.
void Store::refreshOutcomes(J &items) {
    for (auto &x : items) {
        auto q = db.sql("SELECT status,json_extract(detail,'$.use'),json_extract(detail,'$.confidence') "
                        "FROM memories WHERE project=? AND id=? AND revision=?");
        require(
            q.bind(1, project).bind(2, x.at("id").get<string>()).bind(3, x.at("revision").get<Id>()).next(),
            "Missing policy result");
        x["use"] = q.text() == "superseded" ? "history" : q.text(1);
        x["confidence"] = q.real(2);
    }
}

// One transaction covers all listed projects and any new quotes from the supplied source file.
// Trust only the stored rows, never status, confidence or metadata from the snapshot.
J Store::migrate() {
    auto snapshot = readInput(r, 16 * 1024 * 1024);
    require(snapshot.is_object() && !snapshot.empty(), "Expected a project snapshot");
    J result = J::object();
    if (r.has("sources")) {
        Request extra = r;
        extra.args["file"] = r.get("sources");
        extra.args["manual"] = "true";
        auto input = readInput(extra, 16 * 1024 * 1024);
        auto scope = identifier(input.at("project"));
        require(snapshot.contains(scope), "Extra source outside snapshot");
        Store scoped{db, extra, scope, nullptr};
        auto before = db.scalar("SELECT coalesce(max(pk),0) FROM memories");
        scoped.ingest();
        auto added = db.sql("SELECT id FROM memories WHERE pk>?");
        added.bind(1, before);
        while (added.next())
            require(any_of(snapshot[scope].begin(), snapshot[scope].end(),
                           [&](const J &x) { return x.at("id") == added.text(); }),
                    "Unexpected additional quote");
    }
    for (auto &[name, rows] : snapshot.items()) {
        require(rows.is_array() && !rows.empty(), "Invalid snapshot rows");
        Store scoped{db, r, identifier(name), std::move(encoder)};
        set<string> ids;
        for (auto &x : rows) {
            auto id = identifier(x.at("id"));
            auto rev = positive(x.at("revision").dump());
            require(ids.insert(id).second && !scoped.blocked(id) && x.at("status") == "proposed" &&
                        scoped.latest(id) == rev,
                    "Stale, duplicate or forgotten snapshot entry");
            auto q = db.sql(
                "SELECT kind,body,source,ref,detail FROM memories WHERE project=? AND id=? AND revision=?");
            require(q.bind(1, name).bind(2, id).bind(3, rev).next() && x.at("kind") == q.text() &&
                        x.at("text") == q.text(1) && x.at("source") == q.text(2) &&
                        x.at("source_ref") == q.text(3),
                    "Snapshot differs from stored evidence");
            auto d = q.text(4).empty() ? J::object() : J::parse(q.text(4));
            if (d.contains("policy")) {
                result[name].push_back(
                    {{"id", id}, {"revision", rev}, {"unchanged", true}, {"use", d.at("use")}});
                continue;
            }
            require(d == x.at("metadata"), "Snapshot metadata mismatch");
            result[name].push_back(scoped.applyPolicy(id, rev));
        }
        scoped.refreshOutcomes(result[name]);
        encoder = std::move(scoped.encoder);
    }
    return {{"projects", std::move(result)}};
}

J Store::manage() {
    auto q = db.sql("SELECT id,revision,kind,body,source,ref,status,created,confirmed_by,detail,"
                    "coalesce(json_extract(detail,'$.valid_until')<date('now'),0) FROM entries "
                    "WHERE project=? ORDER BY id,revision DESC");
    q.bind(1, project);
    J records = J::array();
    while (q.next()) {
        auto item = record(q);
        auto d = q.text(9).empty() ? J::object() : J::parse(q.text(9));
        item["metadata"] = d;
        item["use"] = q.text(6) == "superseded" ? "history"
                      : q.number(10)            ? "expired"
                                     : d.value("use", q.text(6) == "active" ? "eligible" : "manual");
        records.push_back(std::move(item));
    }
    return {{"records", std::move(records)}};
}

J Store::rectify() {
    auto text = valid(r.get("text"));
    const string prefix = "把「", middle = "」改为「", suffix = "」";
    auto pos = text.find(middle);
    require(text.starts_with(prefix) && text.ends_with(suffix) && pos != string::npos &&
                text.find(middle, pos + middle.size()) == string::npos,
            "Expected 把「旧表述」改为「新表述」");
    auto old = valid(text.substr(prefix.size(), pos - prefix.size()));
    auto replacement =
        valid(text.substr(pos + middle.size(), text.size() - pos - middle.size() - suffix.size()));
    require(wide(old).size() >= 2 && replacement.find(old) == string::npos &&
                sensitivity(replacement) == "personal",
            "Use a specific phrase and a non-sensitive replacement");
    auto q = db.sql("SELECT id,revision,body FROM visible WHERE project=? AND instr(body,?)>0");
    q.bind(1, project).bind(2, old);
    vector<Request> edits;
    while (q.next()) {
        auto body = q.text(2);
        for (size_t i = 0; (i = body.find(old, i)) != string::npos; i += replacement.size())
            body.replace(i, old.size(), replacement);
        Request change = r;
        change.command = "correct";
        change.args["id"] = q.text();
        change.args["revision"] = to_string(q.number(1));
        change.args["text"] = body;
        edits.push_back(std::move(change));
    }
    require(!edits.empty(), "No current match. Use correct with a specific ID and revision.");
    J changes = J::array();
    for (auto &edit : edits) {
        db.sql("UPDATE memories SET detail=json_set(coalesce(detail,'{}'),'$.corrected_phrase',?) "
               "WHERE project=? AND id=? AND revision=?")
            .bind(1, old)
            .bind(2, project)
            .bind(3, edit.get("id"))
            .bind(4, positive(edit.get("revision")))
            .run();
        Store scoped{db, edit, project, std::move(encoder)};
        changes.push_back(scoped.change());
        encoder = std::move(scoped.encoder);
    }
    return {{"corrected", std::move(changes)}};
}
} // namespace pms
