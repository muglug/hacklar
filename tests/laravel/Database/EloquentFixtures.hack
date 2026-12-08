namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Factories\Factory;

/**
 * The relation fixture database plus the ele_* tables of the Eloquent
 * fixture models in tests/fixtures/relations (unique keys, pruning,
 * broadcasting and the model attribute options), with Model's connection
 * resolver pointed at it for factories and the inspector.
 */
async function eloquent_database(): Awaitable<Connection> {
    $db = await relation_database();
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_prunables (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NULL, pruned INTEGER NOT NULL DEFAULT 0)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_soft_prunables (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NULL, deleted_at DATETIME NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_uuid_items (id VARCHAR(36) NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_ordered_uuid_items (id VARCHAR(36) NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_ulid_items (id VARCHAR(26) NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_broadcast_items (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, deleted_at DATETIME NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_broadcast_commits (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_attributed_items (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, secret VARCHAR(120) NULL, slug VARCHAR(120) NOT NULL UNIQUE)',
    ));
    await $db->execute(Sql::raw(
        'CREATE TABLE ele_cast_items (id BIGINT NOT NULL PRIMARY KEY, array_object TEXT NULL, collection TEXT NULL, stringable TEXT NULL, enums TEXT NULL, embedding TEXT NULL, fluent TEXT NULL, uri TEXT NULL)',
    ));
    $connections = new \Illuminate\Database\DatabaseManager();
    $connections->add('default', $db, null);
    \Illuminate\Database\Eloquent\Model::setConnectionResolver($connections);
    return $db;
}

// The collection class EleAttributedItem names with its "collection"
// option.
final class EleItemCollection
    extends
        \Illuminate\Database\Eloquent\Collection<Models\EleAttributedItem> {}

// EleAttributedItem's "policy" option names this class.
/* HAKANA_IGNORE[UnusedClass] Named by the fixture model's UsePolicy attribute. */
final class EleItemPolicy {}

final class EleAttributedItemFactory extends Factory<Models\EleAttributedItem> {
    private static int $next = 0;

    <<__Override>>
    public function definition(): dict<string, mixed> {
        self::$next++;
        return dict[
            'id' => self::$next,
            'name' => 'Item '.self::$next,
            'slug' => 'item-'.self::$next,
        ];
    }

    <<__Override>>
    public function modelName(): class<Models\EleAttributedItem> {
        return Models\EleAttributedItem::class;
    }
}

final class RelUserFactory extends Factory<Models\RelUser> {
    private static int $next = 0;

    <<__Override>>
    public function definition(): dict<string, mixed> {
        self::$next++;
        return dict[
            'id' => self::$next,
            'email' => 'user'.self::$next.'@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ];
    }

    <<__Override>>
    public function modelName(): class<Models\RelUser> {
        return Models\RelUser::class;
    }
}

final class RelPostFactory extends Factory<Models\RelPost> {
    private static int $next = 0;

    <<__Override>>
    public function definition(): dict<string, mixed> {
        self::$next++;
        return dict[
            'id' => self::$next,
            'user_id' => RelUserFactory::new(),
            'title' => 'Post '.self::$next,
        ];
    }

    <<__Override>>
    public function modelName(): class<Models\RelPost> {
        return Models\RelPost::class;
    }
}

final class RelTagFactory extends Factory<Models\RelTag> {
    private static int $next = 0;

    <<__Override>>
    public function definition(): dict<string, mixed> {
        self::$next++;
        return dict['id' => self::$next, 'name' => 'Tag '.self::$next];
    }

    <<__Override>>
    public function modelName(): class<Models\RelTag> {
        return Models\RelTag::class;
    }
}
