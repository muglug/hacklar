namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * The tables of the DbtOf* (users, roles, role_user with an active flag)
 * and DbtSv* (string-keyed articles, article_user with a visible flag)
 * fixtures that the ported BelongsToMany tests share.
 */
async function belongs_to_many_database(): Awaitable<Connection> {
    $db = await SQLiteConnector::open(':memory:');
    foreach (
        vec[
            Sql::raw(
                'CREATE TABLE dbt_of_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_of_roles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_of_role_user (user_id INTEGER NOT NULL, role_id INTEGER NOT NULL, active BOOLEAN NOT NULL DEFAULT 0, PRIMARY KEY (user_id, role_id))',
            ),
            Sql::raw(
                'CREATE TABLE dbt_sv_articles (id VARCHAR(255) NOT NULL PRIMARY KEY, title VARCHAR(255) NOT NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_sv_article_user (article_id VARCHAR(255) NOT NULL, user_id INTEGER NOT NULL, visible BOOLEAN NOT NULL DEFAULT 0, PRIMARY KEY (article_id, user_id))',
            ),
        ] as $ddl
    ) {
        await $db->execute($ddl);
    }
    return $db;
}

// The user and three roles the BelongsToMany tests seed.
async function seed_belongs_to_many_roles(
    Connection $db,
): Awaitable<Models\DbtOfUser> {
    $user = await Models\DbtOfUser::create(
        shape('id' => 1, 'email' => 'taylor@laravel.com'),
        $db,
    );
    await Models\DbtOfRole::query($db)->insert(vec[
        shape('id' => 1, 'name' => 'Admin'),
        shape('id' => 2, 'name' => 'Editor'),
        shape('id' => 3, 'name' => 'Viewer'),
    ]);
    return $user;
}
