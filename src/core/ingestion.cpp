#include "extract.hpp"
#include <algorithm>
#include <numeric>
#include <set>
#include <vector>

namespace pms {
using namespace std;

void validateDate(Db &db, const J &detail) {
    if (!detail.contains("valid_until"))
        return;
    string date = detail.at("valid_until");
    auto q = db.sql("SELECT date(?,'+0 days')");
    require(date.size() == 10 && q.bind(1, date).next() && q.text() == date,
            "Expected a valid YYYY-MM-DD end date");
}

void setDetail(Db &db, Id pk, const J &detail) {
    db.sql("UPDATE memories SET detail=? WHERE pk=?").bind(1, detail.dump()).bind(2, pk).run();
}

J Store::ingest() {
    auto doc = readInput(r, 256 * 1024 * 1024);
    int added = 0, duplicate = 0, hidden = 0, sensitive = 0, reinforced = 0;
    J processed = J::array();
    auto result = extract(doc, project, [&](Candidate c) {
        validateDate(db, c.detail);
        if (c.detail.at("sensitivity") != "personal" || sensitivity(c.source) != "personal" ||
            sensitivity(c.ref) == "secret") {
            ++sensitive;
            return;
        }
        // Key only depends on the extracted quote. Editing the proposal cannot resurrect the original.
        string id = "I-" + sha256Text(c.body);
        if (blocked(id)) {
            ++hidden;
            return;
        }
        auto match = db.sql("SELECT pk,detail,status,id FROM memories WHERE project=? AND body=? "
                            "ORDER BY pk DESC LIMIT 1");
        if (match.bind(1, project).bind(2, c.body).next()) {
            bool direct = !r.has("manual") && c.detail.at("role") == "user" && c.source != "model" &&
                          c.source != "inference" && c.source != "chatgpt_memory_summary";
            // A direct observation can substantiate a previous inference, never a rejection.
            if (direct && match.text(2) == "proposed" && match.text(3) == id && !match.text(1).empty() &&
                J::parse(match.text(1)).value("basis", "") == "inference") {
                auto rev = latest(id) + 1;
                insert(id, rev, c.kind, c.body, c.source, c.ref, false, "");
                setDetail(db, db.last(), c.detail);
                processed.push_back(applyPolicy(id, rev));
                ++added;
                return;
            }
            if (direct && match.text(2) == "active" && !match.text(1).empty() &&
                reinforce(match.number(), J::parse(match.text(1)), c.source, c.ref))
                ++reinforced;
            ++duplicate;
            return;
        }
        if (latest(id)) {
            ++duplicate;
            return;
        }
        insert(id, 1, c.kind, c.body, c.source, c.ref, false, "");
        setDetail(db, db.last(), c.detail);
        if (!r.has("manual"))
            processed.push_back(applyPolicy(id, 1));
        ++added;
    });
    result["inserted"] = added;
    result["unchanged"] = duplicate;
    result["blocked"] = hidden;
    result["skipped_sensitive"] = sensitive;
    result["reinforced"] = reinforced;
    refreshOutcomes(processed);
    result["processed"] = std::move(processed);
    return result;
}

static void linkRelated(J &item, const J &other, double cosine) {
    const string text = item.at("text"), old = other.at("text");
    bool change = changeCue(text) || changeCue(old);
    bool sameKind = item.at("kind") == other.at("kind");
    if (cosine < 0.78 && !(sameKind && change && cosine >= 0.52))
        return;
    auto &links = item["related"];
    J link = {{"id", other.at("id")},
              {"revision", other.at("revision")},
              {"text", old},
              {"status", other.at("status")},
              {"source", other.at("source")},
              {"source_ref", other.at("source_ref")},
              {"cosine", cosine},
              {"reason", change ? "possible_change" : "similar"}};
    if (other.contains("metadata"))
        link["observed_at"] = other.at("metadata").value("observed_at", J(nullptr));
    links.push_back(std::move(link));
    sort(links.begin(), links.end(), [](const J &a, const J &b) { return a["cosine"] > b["cosine"]; });
    if (links.size() > 5)
        links.erase(links.end() - 1);
}

J Store::review() {
    auto limit = positive(r.get("limit", "50"), 200);
    auto offset = r.get("offset", "0") == "0" ? 0 : positive(r.get("offset"));
    bool history = r.has("id");
    string id = history ? identifier(r.get("id")) : "";
    auto q = db.sql("SELECT id,revision,kind,body,source,ref,status,created,confirmed_by,detail,"
                    "coalesce(json_extract(detail,'$.valid_until')<date('now'),0) FROM entries "
                    "WHERE project=? AND ((?='' AND status='proposed' AND json_extract(detail,'$.use') IS "
                    "NULL) OR id=?) "
                    "ORDER BY CASE WHEN ?2<>'' THEN revision ELSE pk END DESC LIMIT ? OFFSET ?");
    q.bind(1, project).bind(2, id).bind(3, id).bind(4, limit + 1).bind(5, offset);
    J items = J::array();
    vector<pair<size_t, Vector>> page;
    bool more = false;
    while (q.next()) {
        if (items.size() == size_t(limit)) {
            more = true;
            break;
        }
        auto item = record(q);
        auto detail = q.text(9).empty() ? J::object() : J::parse(q.text(9));
        if (detail.value("rejected", false))
            item["status"] = "rejected";
        item["metadata"] = detail;
        item["expired"] = bool(q.number(10));
        item["related"] = J::array();
        if (item["status"] == "proposed") {
            // Compare locally, keeping all unconfirmed vectors out of the search index.
            auto body = q.text(3);
            if (wide(body).size() <= 510) {
                auto v = encode(body);
                auto active =
                    db.sql("WITH nearest AS MATERIALIZED (SELECT rowid,distance FROM vectors "
                           "WHERE project=?1 AND embedding MATCH ?2 AND k=5 "
                           "AND rowid IN (SELECT pk FROM visible WHERE project=?1)) "
                           "SELECT "
                           "id,revision,kind,body,source,ref,status,created,confirmed_by,distance,summary "
                           "FROM nearest JOIN visible ON visible.pk=nearest.rowid WHERE project=?1");
                active.bind(1, project).bind(2, v);
                while (active.next()) {
                    auto other = record(active);
                    if (!active.text(10).empty())
                        other["metadata"] = J::parse(active.text(10));
                    linkRelated(item, other, 1 - active.real(9));
                }
                for (const auto &[i, other] : page) {
                    double score = inner_product(v.begin(), v.end(), other.begin(), 0.0);
                    linkRelated(item, items[i], score);
                    linkRelated(items[i], item, score);
                }
                page.emplace_back(items.size(), v);
            } else
                item["comparison_skipped"] = "length";
        }
        items.push_back(std::move(item));
    }
    return {{"records", std::move(items)}, {"offset", offset}, {"has_more", more}};
}

static Id revision(const J &x) {
    require(x.is_number_integer(), "Expected integer revision");
    return positive(x.dump());
}

J Store::decide() {
    auto doc = readInput(r, 16 * 1024 * 1024);
    const auto &actions = doc.at("decisions");
    require(doc.at("format") == "pms-review/1" && doc.at("project") == project && actions.is_array() &&
                !actions.empty(),
            "Invalid review format or project");
    set<string> touched;
    J result = J::array();
    for (const auto &action : actions) {
        string id = identifier(action.at("id"));
        Id rev = revision(action.at("revision"));
        string mode = action.at("action");
        bool edit = mode == "edit", replace = mode == "replace", reject = mode == "reject";
        require(edit || replace || reject || mode == "approve", "Unknown decision");
        require(touched.insert(id).second && latest(id) == rev, "Duplicate, missing or stale decision");
        for (auto &[name, value] : action.items())
            require(name == "id" || name == "revision" || name == "action" ||
                        (replace && (name == "target_id" || name == "target_revision")) ||
                        (edit && (name == "text" || name == "kind" || name == "valid_until")),
                    "Unexpected decision field");
        auto q = db.sql("SELECT pk,kind,body,source,ref,detail FROM memories "
                        "WHERE project=? AND id=? AND revision=? AND status='proposed'");
        require(q.bind(1, project).bind(2, id).bind(3, rev).next(), "Expected a pending record");
        auto pk = q.number();
        auto kind = q.text(1), body = q.text(2), source = q.text(3), ref = q.text(4);
        J detail = q.text(5).empty() ? J::object() : J::parse(q.text(5));
        require(!detail.contains("use"), "Managed memory. Use correct or forget.");
        if (reject) {
            detail["rejected"] = true;
            setDetail(db, pk, detail);
            db.sql("UPDATE memories SET status='superseded' WHERE pk=?").bind(1, pk).run();
        } else if (edit) {
            require(action.contains("text") || action.contains("kind") || action.contains("valid_until"),
                    "Edit requires text, kind or valid_until");
            if (action.contains("text")) {
                body = valid(action.at("text"));
                require(sensitivity(body) != "secret", "Remove possible credentials before editing");
            }
            if (action.contains("kind")) {
                kind = action.at("kind").get<string>();
                require(knownKind(kind), "Unknown memory kind");
            }
            if (action.contains("valid_until")) {
                if (action.at("valid_until").is_null())
                    detail.erase("valid_until");
                else
                    detail["valid_until"] = action.at("valid_until");
                validateDate(db, detail);
            }
            describe(detail, body, kind);
            detail["edited"] = true;
            insert(id, ++rev, kind, body, source, ref, false, "");
            setDetail(db, db.last(), detail);
        } else {
            if (replace) {
                string target = identifier(action.at("target_id"));
                Id targetRev = revision(action.at("target_revision"));
                require(touched.insert(target).second && latest(target) == targetRev,
                        "Missing, duplicated or stale replacement target");
                auto current = db.sql(
                    "SELECT 1 FROM memories WHERE project=? AND id=? AND revision=? AND status='active'");
                require(current.bind(1, project).bind(2, target).bind(3, targetRev).next(),
                        "Target must be active");
                // Move the entire pending lineage so forget(target) removes its evidence too.
                auto prior = db.sql("SELECT count(*),min(revision),max(revision) FROM memories "
                                    "WHERE project=? AND id=? AND confirmed_by IS NULL");
                prior.bind(1, project).bind(2, id).next();
                require(prior.number() == rev && prior.number(1) == 1 && prior.number(2) == rev,
                        "Replacement requires an unconfirmed candidate lineage");
                db.sql("UPDATE memories SET id=?,revision=revision+? WHERE project=? AND id=?")
                    .bind(1, target)
                    .bind(2, targetRev)
                    .bind(3, project)
                    .bind(4, id)
                    .run();
                db.sql("INSERT INTO forgotten VALUES(?,?)").bind(1, project).bind(2, id).run();
                id = target;
                rev += targetRev;
            }
            auto previous = retire(id, rev);
            db.sql("UPDATE memories SET "
                   "status='active',confirmed_by='user:review',supersedes=nullif(?,0) WHERE pk=?")
                .bind(1, previous)
                .bind(2, pk)
                .run();
            indexRow(pk, project, body);
        }
        result.push_back({{"id", id},
                          {"revision", rev},
                          {"status", reject ? "rejected"
                                     : edit ? "proposed"
                                            : "active"}});
    }
    return {{"applied", std::move(result)}};
}
} // namespace pms
