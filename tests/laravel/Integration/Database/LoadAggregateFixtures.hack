namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Illuminate\Database\Connection;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * The rows of laravel/framework's EloquentModelLoad*Test files on the
 * relation fixtures: the base model is RelUser, its related1 and related2
 * relations are posts and contract, and the "number" column is the related
 * row's id (posts 10 and 11, contract 12; contract 13 belongs to another
 * user and is not counted).
 */
async function load_aggregate_database(): Awaitable<Connection> {
    $db = await relation_database();
    await Models\RelUser::create(
        shape(
            'id' => 1,
            'email' => 'user1@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ),
        $db,
    );
    foreach (vec[10, 11] as $id)
        await Models\RelPost::create(
            shape('id' => $id, 'user_id' => 1, 'title' => 'Post'),
            $db,
        );
    await Models\RelContract::create(
        shape('id' => 12, 'user_id' => 1, 'title' => 'Contract'),
        $db,
    );
    await Models\RelContract::create(
        shape('id' => 13, 'user_id' => 2, 'title' => 'Other'),
        $db,
    );
    return $db;
}
