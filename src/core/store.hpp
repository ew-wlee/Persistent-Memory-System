#pragma once
#include "memory.hpp"
#include "db.hpp"
#include <json.hpp>

namespace pms {
using J = nlohmann::json;
void require(bool ok, const std::string &reason);
std::string valid(std::string s, size_t max = 4096);
std::string identifier(std::string s);
int positive(const std::string &s, int max = 1000000000);

// The local owner picker and the per-request grant check must agree.
inline constexpr char shareable[] =
    "status='active' AND length(confirmed_by)>0 "
    "AND coalesce(json_extract(detail,'$.sensitivity'),'personal')='personal' "
    "AND coalesce(json_extract(detail,'$.confidence'),1.0)>=0.75";

struct Store {
    Db &db;
    const Request &r;
    const std::string project;
    std::unique_ptr<Encoder> encoder;
    Vector encode(const std::string &text);
    void indexRow(Id pk, const std::string &scope, const std::string &body);
    void unindex(Id pk);
    void checkSchema();
    J rebuild();
    bool blocked(const std::string &id);
    Id latest(const std::string &id);
    Id retire(const std::string &id, Id rev);
    void insert(const std::string &id, Id rev, const std::string &kind, const std::string &body,
                const std::string &source, const std::string &ref, bool active,
                const std::string &confirmation);
    J importFile();
    J change();
    static J record(Statement &s);
    J readActive();
    J search();
    J benchmark();
    J ingest();
    J review();
    J decide();
    J migrate();
    J manage();
    J rectify();
    J applyPolicy(const std::string &id, Id rev);
    void refreshOutcomes(J &items);
    bool reinforce(Id pk, const J &detail, const std::string &source, const std::string &ref);
    void resolveTopic(const std::string &topic, const std::string &except);
    void clarify(J &out, const std::string &query);
};
void validateDate(Db &, const J &detail);
void setDetail(Db &, Id pk, const J &detail);
std::string topicOf(const std::string &text);
void correctedDetail(Db &, J &detail, const std::string &body, const std::string &kind);
} // namespace pms
