namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\{ModelInfo, ModelInspector};

/**
 * Port of laravel/framework tests/Integration/Database/ModelInspectorTest.php.
 *
 * Hack-forced differences:
 * - The model is the generated EleAttributedItem, whose schema options
 *   give the Fillable, Hidden, CollectedBy and UsePolicy attributes; the
 *   relations come from the list bin/models generates, checked on RelUser.
 * - inspect() takes the model class, built on Model's connection resolver.
 * - model:show takes the registered model name or class; the JSON is
 *   ModelInfo::toArray().
 * - The fixture has no accessors or casts, so the cast and appended
 *   columns are null, and the resource is null (no UseResource).
 */
final class ModelInspectorTest extends TestCase {
    public async function test_extracts_model_data(): Awaitable<void> {
        $db = await eloquent_database();
        $info = await (new ModelInspector())
            ->inspect(Models\EleAttributedItem::class);
        self::assertModelInfo($info->toArray(), $db->getName());
        self::assertSame(
            nameof EleItemCollection,
            $info->offsetGet('collection'),
        );
        self::assertSame(
            nameof Models\EleAttributedItemQuery,
            $info->offsetGet('builder'),
        );
        self::assertNull($info->offsetGet('resource'));
        self::assertSame(vec[], $info->relations);
        self::assertThrows(
            \LogicException::class,
            () ==> $info->offsetSet('class', 'x'),
            nameof ModelInfo.' may not be mutated using array access.',
        );
    }

    public async function test_extracts_relations(): Awaitable<void> {
        await eloquent_database();
        $info = await (new ModelInspector())->inspect(Models\RelUser::class);
        self::assertSame(
            vec[
                shape(
                    'name' => 'posts',
                    'type' => 'HasMany',
                    'related' => nameof Models\RelPost,
                ),
                shape(
                    'name' => 'contract',
                    'type' => 'HasOne',
                    'related' => nameof Models\RelContract,
                ),
            ],
            $info->relations,
        );
        self::assertSame(
            nameof \Illuminate\Database\Eloquent\Collection,
            $info->collection,
        );
        self::assertNull($info->policy);
    }

    public async function test_command_returns_json(): Awaitable<void> {
        $db = await eloquent_database();
        $connections = new \Illuminate\Database\DatabaseManager();
        $connections->add('default', $db, null);
        $artisan = new \Illuminate\Console\Application();
        (
            new \Illuminate\Database\Console\ShowModelCommand(
                $connections,
                dict['EleAttributedItem' => Models\EleAttributedItem::class],
            )
        )->register($artisan);
        list($code, $output) = await run_artisan(
            $artisan,
            vec['model:show', 'EleAttributedItem', '--json'],
        );
        self::assertSame(0, $code);
        $info = \json_decode($output, true) as KeyedContainer<_, _>;
        self::assertModelInfo(dict($info), $db->getName());

        list($_, $output) = await run_artisan(
            $artisan,
            vec['model:show', nameof Models\EleAttributedItem],
        );
        self::assertStringContainsString('slug unique, fillable', $output);
        self::assertStringContainsString('secret nullable, hidden', $output);
    }

    private static function assertModelInfo(
        dict<arraykey, mixed> $info,
        string $database,
    ): void {
        self::assertSame(nameof Models\EleAttributedItem, (
            $info['class'] ?? null
        ));
        self::assertSame($database, ($info['database'] ?? null));
        self::assertSame('ele_attributed_items', ($info['table'] ?? null));
        self::assertSame(nameof EleItemPolicy, ($info['policy'] ?? null));
        $attributes =
            vec(($info['attributes'] ?? null) as KeyedContainer<_, _>);
        self::assertCount(4, $attributes);
        $byName = dict[];
        foreach ($attributes as $attribute) {
            $attribute = $attribute as KeyedContainer<_, _>;
            $byName[(string)$attribute['name']] = $attribute;
        }
        self::assertSame(
            vec['id', 'name', 'secret', 'slug'],
            Vec\keys($byName),
        );
        self::assertFalse(($byName['id']['fillable'] ?? null) as bool);
        self::assertFalse(($byName['id']['nullable'] ?? null) as bool);
        self::assertTrue(($byName['name']['fillable'] ?? null) as bool);
        self::assertFalse(($byName['name']['unique'] ?? null) as bool);
        self::assertTrue(($byName['secret']['nullable'] ?? null) as bool);
        self::assertTrue(($byName['secret']['hidden'] ?? null) as bool);
        self::assertFalse(($byName['secret']['fillable'] ?? null) as bool);
        self::assertTrue(($byName['slug']['unique'] ?? null) as bool);
        self::assertNull(($byName['slug']['cast'] ?? null));
        self::assertNull(($byName['slug']['appended'] ?? null));
        self::assertTrue(
            C\every($byName, $attribute ==> $attribute['type'] is string),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_model_inspector_test(): Awaitable<void> {
    await (new ModelInspectorTest())->run();
}
