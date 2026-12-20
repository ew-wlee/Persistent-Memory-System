#pragma once
#include "embedding.hpp"
#include <sqlite-vec.h>
#include <stdexcept>

namespace pms {
using Id = sqlite3_int64;

class Statement {
    sqlite3_stmt *stmt = nullptr;
    void check(int rc) {
        if (rc != SQLITE_OK)
            throw std::runtime_error(sqlite3_errmsg(sqlite3_db_handle(stmt)));
    }

  public:
    Statement(sqlite3 *db, const char *sql) {
        if (sqlite3_prepare_v2(db, sql, -1, &stmt, nullptr) != SQLITE_OK)
            throw std::runtime_error(sqlite3_errmsg(db));
    }
    Statement(const Statement &) = delete;
    ~Statement() { sqlite3_finalize(stmt); }
    Statement &bind(int i, const std::string &x) {
        check(sqlite3_bind_text(stmt, i, x.data(), x.size(), SQLITE_TRANSIENT));
        return *this;
    }
    Statement &bind(int i, Id x) {
        check(sqlite3_bind_int64(stmt, i, x));
        return *this;
    }
    Statement &bind(int i, const Vector &v) {
        check(sqlite3_bind_blob(stmt, i, v.data(), sizeof(v), SQLITE_TRANSIENT));
        return *this;
    }
    bool next() {
        auto rc = sqlite3_step(stmt);
        if (rc == SQLITE_ROW)
            return true;
        if (rc == SQLITE_DONE)
            return false;
        check(rc);
        return false;
    }
    void run() {
        if (next())
            throw std::runtime_error("Unexpected row");
    }
    Id number(int i = 0) { return sqlite3_column_int64(stmt, i); }
    double real(int i) { return sqlite3_column_double(stmt, i); }
    std::string text(int i = 0) {
        auto s = sqlite3_column_text(stmt, i);
        return s ? reinterpret_cast<const char *>(s) : "";
    }
};

class Db {
    std::unique_ptr<sqlite3, decltype(&sqlite3_close_v2)> handle{nullptr, &sqlite3_close_v2};

  public:
    Db(const fs::path &path, bool create, bool readonly) {
        if (create)
            fs::create_directories(path.parent_path());
        sqlite3 *db = nullptr;
        int flags = readonly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE;
        int rc = sqlite3_open_v2(utf8(path.wstring()).c_str(), &db,
                                 flags | (create ? SQLITE_OPEN_CREATE : 0), nullptr);
        handle.reset(db);
        if (rc)
            throw std::runtime_error("Cannot open local database. Check path, permissions and init.");
        sqlite3_busy_timeout(db, 5000);
        if (sqlite3_vec_init(db, nullptr, nullptr) != SQLITE_OK)
            throw std::runtime_error("sqlite-vec unavailable");
        exec("PRAGMA foreign_keys=ON; PRAGMA secure_delete=ON; PRAGMA temp_store=MEMORY;");
    }
    Db(const Db &) = delete;
    Statement sql(const char *s) { return Statement(handle.get(), s); }
    Id last() { return sqlite3_last_insert_rowid(handle.get()); }
    void exec(const char *sql) {
        if (sqlite3_exec(handle.get(), sql, nullptr, nullptr, nullptr) != SQLITE_OK)
            throw std::runtime_error(sqlite3_errmsg(handle.get()));
    }
    Id scalar(const char *s) {
        auto q = sql(s);
        if (!q.next())
            throw std::runtime_error("No value");
        return q.number();
    }
};

constexpr auto schema = R"SQL(
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE memories(
  pk INTEGER PRIMARY KEY AUTOINCREMENT,
  project TEXT NOT NULL, id TEXT NOT NULL, revision INTEGER NOT NULL CHECK(revision>0),
  kind TEXT NOT NULL, body TEXT NOT NULL,
  status TEXT NOT NULL CHECK(status IN ('active','proposed','superseded')),
  source TEXT NOT NULL, ref TEXT NOT NULL,
  created TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  supersedes INTEGER REFERENCES memories(pk),
  confirmed_by TEXT,
  UNIQUE(project,id,revision)
);
CREATE UNIQUE INDEX live_memory ON memories(project,id) WHERE status='active';
CREATE INDEX memory_scope ON memories(project,status);
CREATE TABLE forgotten(project TEXT NOT NULL,id TEXT NOT NULL, PRIMARY KEY(project,id));
PRAGMA application_id=5262675;
PRAGMA user_version=1;
)SQL";
// Only active versions get a vector. The KNN scan is restricted before LIMIT.
constexpr auto vectorSchema = R"SQL(
CREATE VIRTUAL TABLE vectors USING vec0(
  project text partition key, embedding float[512] distance_metric=cosine, chunk_size=64
);
)SQL";
} // namespace pms
