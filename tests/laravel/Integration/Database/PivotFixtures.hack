namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * The tables of the DbtPvt* fixtures (users, projects and tags with the
 * collaborators, contributors, subscriptions and taggables custom pivots)
 * that the ported EloquentPivot*Test files share.
 */
async function pivot_database(): Awaitable<Connection> {
    $db = await SQLiteConnector::open(':memory:');
    foreach (
        vec[
            Sql::raw(
                'CREATE TABLE dbt_pvt_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_projects (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_collaborators (user_id INTEGER NOT NULL, project_id INTEGER NOT NULL, permissions JSON NULL, PRIMARY KEY (user_id, project_id))',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_contributors (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, project_id INTEGER NOT NULL, permissions JSON NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_subscriptions (user_id INTEGER NOT NULL, project_id INTEGER NOT NULL, status VARCHAR(255) NOT NULL, PRIMARY KEY (user_id, project_id))',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_tags (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_pvt_taggables (tag_id INTEGER NOT NULL, taggable_id INTEGER NOT NULL, taggable_type VARCHAR(255) NOT NULL, PRIMARY KEY (tag_id, taggable_id, taggable_type))',
            ),
        ] as $ddl
    ) {
        await $db->execute($ddl);
    }
    return $db;
}

async function pivot_user(
    Connection $db,
    string $email,
): Awaitable<Models\DbtPvtUser> {
    return await Models\DbtPvtUser::create(shape('email' => $email), $db);
}

async function pivot_project(
    Connection $db,
    string $name,
): Awaitable<Models\DbtPvtProject> {
    return await Models\DbtPvtProject::create(shape('name' => $name), $db);
}
