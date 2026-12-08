namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * An in-memory SQLite database with the tables of the relation fixture
 * models in tests/fixtures/relations, which bin/models generates into
 * tests/fixtures/relations/generated.
 */
async function relation_database(): Awaitable<Connection> {
    $db = await SQLiteConnector::connect(':memory:');
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_countries (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, shortname VARCHAR(20) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_positions (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_users (id BIGINT NOT NULL PRIMARY KEY, email VARCHAR(255) NOT NULL, country_id BIGINT NOT NULL, position_id BIGINT NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_posts (id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_contracts (id BIGINT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_tags (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_images (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_post_tag (post_id BIGINT NOT NULL, tag_id BIGINT NOT NULL, flag VARCHAR(40) NULL, created_at DATETIME NULL, updated_at DATETIME NULL, PRIMARY KEY (post_id, tag_id))',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE rel_taggables (tag_id BIGINT NOT NULL, taggable_type VARCHAR(40) NOT NULL, taggable_id BIGINT NOT NULL, PRIMARY KEY (tag_id, taggable_type, taggable_id))',
    ));
    return $db;
}
