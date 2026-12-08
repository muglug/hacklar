namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Sql;
use type Illuminate\Database\Connection;

/**
 * The relation and Eloquent fixture database plus the dbt_* tables of the
 * fixture models in tests/fixtures/relations that the ported
 * tests/Integration/Database files use. Model's connection resolver points
 * at it, so the static model calls reach it too.
 */
async function integration_database(): Awaitable<Connection> {
    $db = await \Hacklar\Test\Laravel\Database\eloquent_database();
    foreach (integration_tables() as $ddl)
        await $db->execute($ddl);
    return $db;
}

function integration_tables(): vec<Sql> {
    return vec[
        Sql::raw(
            'CREATE TABLE dbt_aggregate_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, c INTEGER NOT NULL, name VARCHAR(255) NOT NULL, balance INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_auto_filled_models (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, project TEXT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, body VARCHAR(255) NULL, post_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_four (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, one_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_fresh_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_hint_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, status INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_hm_logins (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, login_time DATETIME NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_hm_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, title VARCHAR(255) NOT NULL UNIQUE, views INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_hm_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_json_table (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, json_col TEXT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_like_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(200) NOT NULL, email TEXT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_my_posts (my_id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_one (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_paginate_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, user_id INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_paginate_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_post_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, foreign_id BIGINT NOT NULL, related_id BIGINT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_refresh_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL, deleted_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_roles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL, deleted_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_three (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, two_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_touch_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL, title VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_touch_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_ts_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL UNIQUE, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_ts_users_created_at (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL UNIQUE, created_at VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_ts_users_updated_at (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL UNIQUE, updated_at VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_two (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, one_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_unique_composite (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, first_name VARCHAR(255) NOT NULL, last_name VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_unique_single (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_update1 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, title VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_update2 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, job VARCHAR(255) NULL, deleted_at DATETIME NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_update3 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, counter INTEGER NOT NULL, deleted_at DATETIME NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_update4 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, views INTEGER NOT NULL DEFAULT 0, likes INTEGER NOT NULL DEFAULT 0, name VARCHAR(255) NULL, deleted_at DATETIME NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL, address VARCHAR(255) NOT NULL)',
        ),
    ];
}
