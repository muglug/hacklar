namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Casts\{
    ArrayObject,
    AsArrayObject,
    AsCollection,
    AsEnumArrayObject,
    AsEnumCollection,
    AsFluent,
    AsStringable,
    AsUri,
    AsVector,
    Json,
};
use type Illuminate\Support\{Collection, Fluent, Stringable, Uri};

enum CastStatus: string {
    Draft = 'draft';
    Published = 'published';
}

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseCustomCastsTest.php.
 *
 * Hack-forced differences:
 * - The model is the generated EleCastItem with typed accessors binding
 *   each caster through getClassCastableAttributeValue(), since Hack has
 *   no $casts array or magic properties.
 * - Cast values are nonnull, so a null column reads as an empty
 *   ArrayObject, Collection or Stringable, and the nullable-cast cases
 *   (test_nullable_class_casts_persist_real_null and the
 *   AsArrayObject::nullable() variants) are left out.
 * - ArrayObject has no nested write-through ($o['meta']['title'] = ...),
 *   since Hack has no ArrayAccess on objects; nested values are set whole.
 *
 * Left out:
 * - test_as_html_string_is_serialized_as_string: AsHtmlString is not
 *   ported (HtmlString's toHtml() is not pure, which CastsAttributes::set
 *   requires).
 * - The encrypted array object and collection casts: encryption is not
 *   pure either.
 * - The hashed password cast: covered by the hashed cast tests.
 *
 * Added: the enum, fluent, URI, vector and Json casts, and AsCollection::of()
 * with typed item callbacks.
 */
final class DatabaseCustomCastsTest extends TestCase {
    public async function test_custom_casting(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new CastItem($db);
        $model->id = 1;
        $model->setArrayObject(new ArrayObject(dict['name' => 'Taylor']));
        $model->setCollection(new Collection(dict['name' => 'Taylor']));
        $model->setStringable(new Stringable('Taylor'));
        await $model->save();

        $model = (await CastItem::find(1, $db)) as CastItem;
        self::assertSame(
            dict['name' => 'Taylor'],
            $model->arrayObject()->toArray(),
        );
        self::assertSame(dict['name' => 'Taylor'], $model->collection()->all());
        self::assertSame('Taylor', $model->stringable()->toString());

        $object = $model->arrayObject();
        $object->offsetSet('age', 34);
        $object->offsetSet('meta', dict['title' => 'Developer']);
        $model->setArrayObject($object);
        await $model->save();

        $model = (await CastItem::find(1, $db)) as CastItem;
        self::assertEquals(
            dict[
                'name' => 'Taylor',
                'age' => 34,
                'meta' => dict['title' => 'Developer'],
            ],
            $model->arrayObject()->toArray(),
        );
    }

    public async function test_custom_casting_nullable_values(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $model = new CastItem($db);
        $model->id = 2;
        await $model->save();

        $model = (await CastItem::find(2, $db)) as CastItem;
        self::assertCount(0, $model->arrayObject());
        self::assertCount(0, $model->collection());
        self::assertSame('', $model->stringable()->toString());
    }

    public async function test_enum_casts(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new CastItem($db);
        $model->id = 3;
        $model->enums = '["draft","published"]';
        self::assertSame(
            vec[CastStatus::Draft, CastStatus::Published],
            vec($model->enumCollection()->all()),
        );
        self::assertSame(
            CastStatus::Published,
            $model->enumArrayObject()->offsetGet(1),
        );
        $model->setEnumCollection(new Collection(vec[CastStatus::Published]));
        self::assertSame('["published"]', $model->enums);
    }

    public async function test_fluent_uri_and_vector_casts(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new CastItem($db);
        $model->id = 4;
        $model->setFluent(new Fluent(dict['name' => 'Taylor']));
        $model->setUri(Uri::of('https://laravel.com/docs?page=1'));
        $model->setEmbedding(vec[0.5, -1.25, 3.0]);
        await $model->save();

        $model = (await CastItem::find(4, $db)) as CastItem;
        self::assertSame('Taylor', $model->fluent()->get('name'));
        self::assertSame('laravel.com', $model->uri()->host());
        self::assertSame(vec[0.5, -1.25, 3.0], $model->embedding());
        self::assertSame('[0.5,-1.25,3.0]', $model->embedding);
    }

    public function test_collection_of_maps_items(): void {
        $cast = AsCollection::of(
            (mixed $item) ==> \HH\Lib\Str\uppercase($item as string),
            (string $item)[] ==> \HH\Lib\Str\lowercase($item),
        );
        self::assertSame(
            dict['a' => 'TAYLOR', 'b' => 'OTWELL'],
            $cast->get('{"a":"taylor","b":"otwell"}')->all(),
        );
        self::assertSame(
            '{"name":"taylor"}',
            $cast->set(new Collection(dict['name' => 'TAYLOR'])),
        );
    }

    public function test_json_encoder_can_be_replaced(): void {
        Json::encodeUsing(($_value, $_flags) ==> 'custom');
        try {
            self::assertSame('custom', Json::encode(dict['a' => 1]));
        } finally {
            Json::encodeUsing(null);
        }
        self::assertSame('{"a":1}', Json::encode(dict['a' => 1]));
        self::assertSame(dict['a' => 1], Json::decode('{"a":1}'));
    }
}

final class CastItem extends Models\EleCastItem {
    public function arrayObject(): ArrayObject<arraykey, mixed> {
        return AsArrayObject::castUsing(vec[])->get($this->array_object);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setArrayObject(ArrayObject<arraykey, mixed> $value): this {
        return $this->setClassCastableAttribute(
            #array_object,
            AsArrayObject::castUsing(vec[]),
            $value,
        );
    }

    public function collection(): Collection<arraykey, mixed> {
        return AsCollection::castUsing(vec[])->get($this->collection);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setCollection(Collection<arraykey, mixed> $value): this {
        return $this->setClassCastableAttribute(
            #collection,
            AsCollection::castUsing(vec[]),
            $value,
        );
    }

    public function stringable(): Stringable {
        return $this->getClassCastableAttributeValue<?string, Stringable>(
            #stringable,
            AsStringable::castUsing(vec[]),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setStringable(Stringable $value): this {
        return $this->setClassCastableAttribute(
            #stringable,
            AsStringable::castUsing(vec[]),
            $value,
        );
    }

    public function enumCollection(): Collection<arraykey, CastStatus> {
        return AsEnumCollection::of(CastStatus::class)->get($this->enums);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setEnumCollection(
        Collection<arraykey, CastStatus> $value,
    ): this {
        return $this->setClassCastableAttribute(
            #enums,
            AsEnumCollection::of(CastStatus::class),
            $value,
        );
    }

    public function enumArrayObject(): ArrayObject<arraykey, CastStatus> {
        return AsEnumArrayObject::of(CastStatus::class)->get($this->enums);
    }

    public function fluent(): Fluent {
        return $this->getClassCastableAttributeValue<?string, Fluent>(
            #fluent,
            AsFluent::castUsing(vec[]),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setFluent(Fluent $value): this {
        return $this->setClassCastableAttribute(
            #fluent,
            AsFluent::castUsing(vec[]),
            $value,
        );
    }

    public function uri(): Uri {
        return $this->getClassCastableAttributeValue<?string, Uri>(
            #uri,
            AsUri::castUsing(vec[]),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setUri(Uri $value): this {
        return $this->setClassCastableAttribute(
            #uri,
            AsUri::castUsing(vec[]),
            $value,
        );
    }

    public function embedding(): vec<float> {
        return AsVector::castUsing(vec[])->get($this->embedding);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent setter. */
    public function setEmbedding(vec<float> $value): this {
        return $this->setClassCastableAttribute(
            #embedding,
            AsVector::castUsing(vec[]),
            $value,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_custom_casts_test(): Awaitable<void> {
    await (new DatabaseCustomCastsTest())->run();
}
