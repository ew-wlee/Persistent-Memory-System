#include "plugin.hpp"
#include <set>

namespace pms {
using namespace std;
namespace {
struct Change {
    string project, id, text, kind;
    int revision = 0;
};

// A mutation may target only a current, shareable record. A pending newer version
// must be reviewed by its owner before another client can replace or erase it.
J target(Store &s, const string &id, int rev, bool erase) {
    auto q =
        s.db.sql((string("SELECT body FROM visible WHERE project=? AND id=? AND revision=? AND ") + shareable)
                     .c_str());
    require(q.bind(1, s.project).bind(2, id).bind(3, rev).next() && sensitivity(q.text()) == "personal" &&
                s.latest(id) == rev,
            "Stale or unavailable record");
    J result = {{"id", s.project + "@" + id}, {"project", s.project}, {"revision", rev}, {"text", q.text()}};
    if (erase) {
        auto history = s.db.sql("SELECT body,detail,status FROM entries WHERE project=? AND id=?");
        history.bind(1, s.project).bind(2, id);
        int versions = 0;
        while (history.next()) {
            auto d = history.text(1).empty() ? J::object() : J::parse(history.text(1));
            require(history.text(2) != "proposed" && sensitivity(history.text()) == "personal" &&
                        d.value("sensitivity", "personal") == "personal" &&
                        d.value("confidence", 1.0) >= 0.75 && d.value("use", "eligible") == "eligible",
                    "Restricted history");
            ++versions;
        }
        result["versions_to_erase"] = versions;
    }
    return result;
}
string clean(const J &row) {
    auto text = valid(row.at("text"));
    const char *space = " \r\n\t";
    text = text.substr(text.find_first_not_of(space),
                       text.find_last_not_of(space) - text.find_first_not_of(space) + 1);
    require(wide(text).size() <= 510, "Split long memories");
    return text;
}
} // namespace

J mutate(Request request, ModelSession &model, const Rights &rights, const string &action, const J &items,
         const J &approved) {
    bool batch = action == "archive", erase = action == "forget", edit = action == "correct";
    require(batch || erase || edit || action == "remember", "Unknown operation");
    require(items.is_array() && !items.empty() && (batch || erase || items.size() == 1), "Invalid records");
    request.command = "plugin";
    Db db(request.db, false, false);
    db.exec("BEGIN IMMEDIATE");
    Store s{db, request, "", nullptr};
    s.checkSchema();
    vector<Change> changes;
    set<pair<string, string>> seen, topics;
    set<string> newProjects;
    J preview = {{"action", action}, {"records", J::array()}, {"skipped", 0}, {"categories", J::object()}};
    int skipped = 0;
    bool confirm = batch || erase;
    for (auto &row : items) {
        Change c;
        if (erase || edit) {
            auto key = row.at("id").get<string>();
            auto at = key.find('@');
            require(at != string::npos && row.at("revision").is_number_integer() &&
                        row.size() == (erase ? 2 : 3),
                    "Invalid target");
            c.project = identifier(key.substr(0, at));
            c.id = identifier(key.substr(at + 1));
            c.revision = positive(row.at("revision").dump());
        } else {
            c.project = identifier(row.at("project"));
            c.kind = row.value("kind", "decision");
            require(knownKind(c.kind) && row.size() == 2 + row.count("kind"), "Invalid category");
        }
        require(rights.project(c.project), "Scope denied");
        Store scope{db, request, c.project, nullptr};
        if (!erase) {
            c.text = clean(row);
            if (sensitivity(c.text) != "personal" || sensitivity(c.project) != "personal") {
                require(!edit, "Sensitive edit");
                ++skipped;
                continue;
            }
        }
        if (erase || edit) {
            require(seen.emplace(c.project, c.id).second, "Duplicate target");
            auto before = target(scope, c.id, c.revision, erase);
            if (edit) {
                require(!scope.blocked("I-" + sha256Text(c.text)), "Forgotten content");
                before["replacement"] = c.text;
            }
            preview["records"].push_back(before);
        } else {
            c.id = "I-" + sha256Text(c.text);
            auto duplicate = db.sql("SELECT 1 FROM entries WHERE project=? AND (body=? OR id=?)");
            if (scope.blocked(c.id) || !seen.emplace(c.project, c.id).second ||
                duplicate.bind(1, c.project).bind(2, c.text).bind(3, c.id).next()) {
                ++skipped;
                continue;
            }
            auto exists = db.sql((string("SELECT 1 FROM visible WHERE project=? AND ") + shareable).c_str());
            if (!exists.bind(1, c.project).next()) {
                newProjects.insert(c.project);
                confirm = true;
            }
            J entry = {{"project", c.project}, {"kind", c.kind}, {"text", c.text}};
            auto topic = topicOf(c.text);
            if (!topic.empty()) {
                // Never silently retire an assertion. Show the old version and
                // bind confirmation to that version. Competing batch items are skipped.
                if (!topics.emplace(c.project, topic).second) {
                    ++skipped;
                    continue;
                }
                auto old = db.sql("SELECT id,revision,body FROM visible WHERE project=?");
                old.bind(1, c.project);
                while (old.next()) {
                    if (topicOf(old.text(2)) != topic)
                        continue;
                    require(!c.revision, "Resolve multiple assertions first");
                    c.id = old.text();
                    c.revision = static_cast<int>(old.number(1));
                    entry["replaces"] = target(scope, c.id, c.revision, false);
                    confirm = true;
                }
            }
            if (changeCue(c.text) || row.value("kind", "") == "profile")
                confirm = true;
            auto &count = preview["categories"][c.kind];
            count = count.is_null() ? 1 : count.get<int>() + 1;
            preview["records"].push_back(entry);
        }
        changes.push_back(c);
    }
    preview["new_projects"] = newProjects;
    preview["skipped"] = skipped;
    preview["count"] = changes.size();
    if (!approved.is_null())
        require(approved == preview, "Preview changed");
    if (confirm && approved.is_null() && !changes.empty())
        return preview; // connection close rolls back, including any schema upgrade
    if (model.directory == request.model)
        s.encoder = std::move(model.encoder);
    J results = J::array();
    for (auto &c : changes) {
        Store scope{db, request, c.project, std::move(s.encoder)};
        if (erase || c.revision) {
            request.command = erase ? "forget" : "correct";
            request.args = {
                {"id", c.id}, {"revision", to_string(c.revision)}, {"text", c.text}, {"single", "1"}};
            scope.change();
        } else {
            scope.insert(c.id, 1, c.kind, c.text, "plugin", action, true,
                         approved.is_null() ? "policy:v1" : "user:archive");
            auto pk = db.last();
            J detail = J::object();
            correctedDetail(db, detail, c.text, c.kind);
            detail.erase("edited");
            detail["basis"] = approved.is_null() ? "user_statement" : "confirmed_summary";
            detail["confidence"] = approved.is_null() ? 0.9 : 1.0;
            setDetail(db, pk, detail);
        }
        results.push_back({{"id", c.project + "@" + c.id}, {"revision", c.revision + !erase}});
        s.encoder = std::move(scope.encoder);
    }
    require(rights.current(), "Grant changed");
    if (!changes.empty())
        db.exec("COMMIT");
    model.directory = request.model;
    model.encoder = std::move(s.encoder);
    return {{"records", results}, {"skipped", skipped}, {erase ? "deleted" : "saved", changes.size()}};
}
} // namespace pms
