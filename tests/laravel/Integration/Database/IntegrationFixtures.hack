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
            'CREATE TABLE dbt_actions (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, label VARCHAR(255) NOT NULL, start TIMESTAMP NOT NULL, end TIMESTAMP NULL, analyze BOOLEAN NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_aggregate_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, c INTEGER NOT NULL, name VARCHAR(255) NOT NULL, balance INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_auto_filled_models (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, project TEXT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_bm_article_user (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, article_id INTEGER NOT NULL, user_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_bm_articles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_bm_lazy_article_user (article_id INTEGER NOT NULL, user_id INTEGER NOT NULL, PRIMARY KEY (article_id, user_id))',
        ),
        Sql::raw(
            'CREATE TABLE dbt_bm_lazy_articles (aid INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_bm_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL UNIQUE)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, body VARCHAR(255) NULL, post_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_cp_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, user_id INTEGER NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_cp_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_custom_events (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, custom_attribute BOOLEAN NULL, observer_attribute BOOLEAN NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_dc_models (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, amount TEXT NULL, decimal_field_2 DECIMAL(8, 2) NULL, decimal_field_4 DECIMAL(8, 4) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_event_models (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_example (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, title VARCHAR(255) NULL, status VARCHAR(255) NULL, credits INTEGER NULL, payload JSON NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_example_credits (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, example_id INTEGER NOT NULL, credits INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_explain (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, created_at TIMESTAMP NULL, updated_at TIMESTAMP NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_four (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, one_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_fresh_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_gs_items (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, active INTEGER NOT NULL DEFAULT 1, approved INTEGER NOT NULL DEFAULT 0, should_approve INTEGER NOT NULL DEFAULT 0, email VARCHAR(255) NULL, password VARCHAR(255) NULL, foo VARCHAR(255) NULL, bar VARCHAR(255) NULL, col1 VARCHAR(255) NULL, col2 VARCHAR(255) NULL, related_id INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_gs_items2 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, active INTEGER NOT NULL DEFAULT 1, approved INTEGER NOT NULL DEFAULT 0, should_approve INTEGER NOT NULL DEFAULT 0, email VARCHAR(255) NULL, password VARCHAR(255) NULL, foo VARCHAR(255) NULL, bar VARCHAR(255) NULL, col1 VARCHAR(255) NULL, col2 VARCHAR(255) NULL, related_id INTEGER NULL)',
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
            'CREATE TABLE dbt_immutable (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, date_field DATE NULL, datetime_field DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_jc_casts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, basic_string_as_json_field TEXT NULL, json_string_as_json_field TEXT NULL, array_as_json_field TEXT NULL, object_as_json_field TEXT NULL, collection_as_json_field TEXT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_json_table (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, json_col TEXT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lazy_one (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lazy_three (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, one_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lazy_two (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, one_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lc_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lc_likes (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lc_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, some_default_value INTEGER NOT NULL DEFAULT 100, deleted_at TIMESTAMP NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_like_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(200) NOT NULL, email TEXT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lm_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, parent_id INTEGER NULL, post_id INTEGER NOT NULL, content VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_lm_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, first_comment_id INTEGER NULL, content VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_ls_items (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, active INTEGER NOT NULL DEFAULT 0, type VARCHAR(255) NULL, firstWhere INTEGER NOT NULL DEFAULT 0, secondWhere INTEGER NOT NULL DEFAULT 0)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mc_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, commentable_type VARCHAR(255) NOT NULL, commentable_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mc_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_visible BOOLEAN NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mc_videos (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, video_visible BOOLEAN NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_actions (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, target_type VARCHAR(255) NULL, target_id INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_articles (slug VARCHAR(255) NOT NULL PRIMARY KEY)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_attachments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, attachable_type VARCHAR(255) NULL, attachable_id INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NULL, commentable_type VARCHAR(255) NULL, commentable_id INTEGER NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_keyed_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, commentable_type VARCHAR(255) NOT NULL, commentable_id VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_likes (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, user_id INTEGER NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, deleted_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_uuid_videos (id VARCHAR(255) NOT NULL PRIMARY KEY)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_videos (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_mo_views (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, video_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_model1 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, nullable_date TIMESTAMP NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_model2 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, title VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_my_posts (my_id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_one (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oo_logins (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oo_states (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, state VARCHAR(255) NOT NULL, type VARCHAR(255) NOT NULL, user_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oo_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oom_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, commentable_type VARCHAR(255) NULL, commentable_id INTEGER NULL, score INTEGER NOT NULL DEFAULT 0)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oom_products (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_oom_states (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, stateful_type VARCHAR(255) NOT NULL, stateful_id INTEGER NOT NULL, state VARCHAR(255) NOT NULL, type VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_paginate_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, user_id INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_paginate_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_pi_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, commentable_id INTEGER NOT NULL, commentable_type VARCHAR(255) NOT NULL, user_id INTEGER NOT NULL, body TEXT NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_pi_likes (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, likeable_id INTEGER NOT NULL, likeable_type VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_pi_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, title VARCHAR(255) NOT NULL, body TEXT NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_pi_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL UNIQUE, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_post_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, foreign_id BIGINT NOT NULL, related_id BIGINT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_qe_enum_casts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, string_status VARCHAR(100) NULL, integer_status INTEGER NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_refresh_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL, deleted_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_roles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, created_at DATETIME NULL, updated_at DATETIME NULL, deleted_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_sc_casts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, array_attributes VARCHAR(255) NOT NULL, json_attributes VARCHAR(255) NOT NULL, object_attributes VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_sl_model1 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, number INTEGER NOT NULL DEFAULT 1)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_sl_model2 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, model_1_id INTEGER NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE dbt_sl_model3 (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, model_2_id INTEGER NOT NULL)',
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
