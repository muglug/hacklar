namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * The tables of the DbtEb* fixtures (users with a parent, posts, comments
 * with a commentable morph, roles and role_user) plus the soft-deleting
 * DbtMoUser that the ported
 * DatabaseEloquentBuilderTest uses.
 */
async function eloquent_builder_database(): Awaitable<Connection> {
    $db = await SQLiteConnector::open(':memory:');
    foreach (
        vec[
            Sql::raw(
                'CREATE TABLE dbt_eb_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, parent_id INTEGER NULL, votes INTEGER NOT NULL DEFAULT 0, balance INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_eb_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NULL, title VARCHAR(255) NOT NULL, views INTEGER NOT NULL DEFAULT 0, created_at DATETIME NULL, updated_at DATETIME NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_eb_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NULL, body VARCHAR(255) NOT NULL, commentable_type VARCHAR(255) NULL, commentable_id INTEGER NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_eb_roles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_mo_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, deleted_at DATETIME NULL)',
            ),
            Sql::raw(
                'CREATE TABLE dbt_eb_role_user (user_id INTEGER NOT NULL, role_id INTEGER NOT NULL, PRIMARY KEY (user_id, role_id))',
            ),
        ] as $ddl
    ) {
        await $db->execute($ddl);
    }
    return $db;
}

// Four users (taylor, otwell, abigail, dayle; dayle's parent is taylor),
// three posts of taylor's and one of abigail's, comments on the first post
// and two roles, admin attached to taylor and abigail.
async function seed_eloquent_builder(Connection $db): Awaitable<void> {
    await Models\DbtEbUser::query($db)->insert(vec[
        shape(
            'id' => 1,
            'name' => 'taylor',
            'parent_id' => null,
            'votes' => 10,
            'balance' => 100,
        ),
        shape(
            'id' => 2,
            'name' => 'otwell',
            'parent_id' => null,
            'votes' => 20,
            'balance' => 50,
        ),
        shape(
            'id' => 3,
            'name' => 'abigail',
            'parent_id' => null,
            'votes' => 30,
            'balance' => 0,
        ),
        shape(
            'id' => 4,
            'name' => 'dayle',
            'parent_id' => 1,
            'votes' => 40,
            'balance' => 25,
        ),
    ]);
    await Models\DbtEbPost::query($db)->insert(vec[
        shape('id' => 1, 'user_id' => 1, 'title' => 'first', 'views' => 5),
        shape('id' => 2, 'user_id' => 1, 'title' => 'second', 'views' => 15),
        shape('id' => 3, 'user_id' => 1, 'title' => 'third', 'views' => 25),
        shape('id' => 4, 'user_id' => 3, 'title' => 'fourth', 'views' => 35),
    ]);
    await Models\DbtEbComment::query($db)->insert(vec[
        shape(
            'id' => 1,
            'post_id' => 1,
            'body' => 'nice',
            'commentable_type' => 'post',
            'commentable_id' => 1,
        ),
        shape(
            'id' => 2,
            'post_id' => 1,
            'body' => 'great',
            'commentable_type' => 'user',
            'commentable_id' => 2,
        ),
        shape(
            'id' => 3,
            'post_id' => 4,
            'body' => 'orphan',
            'commentable_type' => null,
            'commentable_id' => null,
        ),
    ]);
    await Models\DbtEbRole::query($db)->insert(vec[
        shape('id' => 1, 'name' => 'admin'),
        shape('id' => 2, 'name' => 'editor'),
    ]);
    await Models\DbtEbRoleUser::query($db)->insert(vec[
        shape('user_id' => 1, 'role_id' => 1),
        shape('user_id' => 3, 'role_id' => 1),
        shape('user_id' => 3, 'role_id' => 2),
    ]);
}
