namespace Hacklar\Test\Laravel\Foundation;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Http\Request;
use function Hacklar\Test\Laravel\Database\eloquent_database;

/**
 * Port of laravel/framework tests/Foundation/FoundationFormRequestModelTest.php.
 *
 * Hack-forced differences:
 * - The model is given as its query (RelUser::query($db)) where Laravel
 *   takes a class name or guesses one from the input key, since a Hack
 *   class cannot be found or built by name.
 * - The callback returns the builder, as the typed whereNested() needs.
 * - BlogPost is the relation fixture RelUser on an in-memory SQLite
 *   database; its country_id stands for account_id.
 * - The lookups are awaited, and models() returns a vec of models.
 *
 * Left out:
 * - Model class discovery from the input key and the class-or-callback
 *   second argument (guessModelClass() is not ported; the query is given
 *   explicitly): testModelClassCanBeDiscoveredFromTheInputKey,
 *   testDiscoveryPrefersTheModelsNamespaceWhenBothClassesExist,
 *   testDiscoveryFallsBackToTheApplicationNamespace,
 *   testCallbackCanBePassedAsTheSecondArgument,
 *   testCallbackCanBePassedWithANullClass, testModelOrFailCanDiscoverTheModelClass,
 *   testModelOrFailSupportsACallbackAsTheSecondArgument,
 *   testModelsCanDiscoverTheModelClass,
 *   testModelsCanDiscoverAModelInTheApplicationNamespace,
 *   testModelsSupportsACallbackAsTheSecondArgument,
 *   testModelsSupportsANullClassAndCallback, testUnknownModelClassThrowsAnError.
 * - Cases ported under the explicit-class names above:
 *   testEmptyInputReturnsNullWithoutResolvingAClassOrCallingTheCallback
 *   (testEmptyInputReturnsNullWithoutCallingTheCallback),
 *   testArrayInputReturnsNullForStringKeys (testArrayInputReturnsNull),
 *   testModelOrFailThrowsForEmptyInput and testModelOrFailThrowsForArrayInput
 *   (testModelOrFailThrowsForEmptyAndArrayInput),
 *   testModelsReturnsAnEmptyCollectionWithoutQueryingForMissingOrEmptyInput
 *   (testModelsReturnsAnEmptyListForMissingOrEmptyInput),
 *   testModelsIgnoresNestedArrayInputForIntegerKeys and
 *   testModelsIgnoresNestedArrayInputForStringKeys
 *   (testModelsIgnoresNestedArrayInput).
 * - RelUser has no global scope to remove:
 *   testGlobalScopesAreAppliedAndCanBeRemovedByTheCallback.
 * - Custom string primary keys and custom collections (RelUser has an
 *   integer key; models() returns a vec):
 *   testCustomStringPrimaryKeyCanBeUsedWithNestedInput,
 *   testModelsUsesCustomPrimaryKeysAndNestedInput,
 *   testModelsPreservesCustomCollectionsForEmptyInput.
 */
final class FoundationFormRequestModelTest extends TestCase {
    public async function testModelCanBeRetrievedUsingAnExplicitClass(
    ): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['article_id' => 1]);

        $model =
            await $request->model('article_id', Models\RelUser::query($db));
        self::assertSame(1, $model?->id);
    }

    public async function testCallbackCanBePassedWithAnExplicitClass(
    ): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['article_id' => 1]);

        $model = await $request->model(
            'article_id',
            Models\RelUser::query($db),
            $query ==> $query->where(#country_id, 1),
        );
        self::assertSame(1, $model?->id);

        self::assertNull(await $request->model(
            'article_id',
            Models\RelUser::query($db),
            $query ==> $query->where(#country_id, 2),
        ));
    }

    public async function testEmptyInputReturnsNullWithoutCallingTheCallback(
    ): Awaitable<void> {
        $db = await self::seed();
        foreach (
            vec[
                dict[],
                dict['blog_post_id' => null],
                dict['blog_post_id' => ''],
                dict['blog_post_id' => '   '],
            ] as $input
        ) {
            $request = self::request($input);
            self::assertNull(await $request->model(
                'blog_post_id',
                Models\RelUser::query($db),
                $_ ==> {
                    throw new \Exception(
                        'The callback should not be called for empty input.',
                    );
                },
            ));
        }
    }

    public async function testArrayInputReturnsNull(): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['blog_post_id' => vec[1, 2]]);

        self::assertNull(
            await $request->model('blog_post_id', Models\RelUser::query($db)),
        );
    }

    public async function testMissingRecordReturnsNull(): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['blog_post_id' => 99]);

        self::assertNull(
            await $request->model('blog_post_id', Models\RelUser::query($db)),
        );
    }

    public async function testZeroIsAValidIdentifier(): Awaitable<void> {
        $db = await self::seed(vec[0]);
        $request = self::request(dict['blog_post_id' => 0]);

        $model =
            await $request->model('blog_post_id', Models\RelUser::query($db));
        self::assertSame(0, $model?->id);
    }

    public async function testNestedInputKeysAreRead(): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['article' => dict['id' => 2]]);

        $model =
            await $request->model('article.id', Models\RelUser::query($db));
        self::assertSame(2, $model?->id);
    }

    public async function testModelOrFailSupportsAnExplicitClassAndCallback(
    ): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['article_id' => 1]);

        $model = await $request->modelOrFail(
            'article_id',
            Models\RelUser::query($db),
            $query ==> $query->where(#country_id, 1),
        );
        self::assertSame(1, $model->id);
    }

    public async function testModelOrFailThrowsWhenTheRecordDoesNotExist(
    ): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['blog_post_id' => 123]);

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $request->modelOrFail(
                'blog_post_id',
                Models\RelUser::query($db),
            ),
        );
    }

    public async function testModelOrFailThrowsWhenTheCallbackExcludesTheRecord(
    ): Awaitable<void> {
        $db = await self::seed();
        $request = self::request(dict['blog_post_id' => 1]);

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $request->modelOrFail(
                'blog_post_id',
                Models\RelUser::query($db),
                $query ==> $query->where(#country_id, 2),
            ),
        );
    }

    public async function testModelOrFailThrowsForEmptyAndArrayInput(
    ): Awaitable<void> {
        $db = await self::seed(vec[0]);
        foreach (
            vec[
                dict[],
                dict['blog_post_id' => null],
                dict['blog_post_id' => ''],
                dict['blog_post_id' => vec[0]],
            ] as $input
        ) {
            $request = self::request($input);
            await self::assertThrowsAsync(
                ModelNotFoundException::class,
                () ==> $request->modelOrFail(
                    'blog_post_id',
                    Models\RelUser::query($db),
                    $query ==> $query->where(#country_id, 1),
                ),
            );
        }
    }

    public async function testModelOrFailCanRetrieveAZeroIdentifier(
    ): Awaitable<void> {
        $db = await self::seed(vec[0]);
        $request = self::request(dict['blog_post_id' => 0]);

        $model = await $request->modelOrFail(
            'blog_post_id',
            Models\RelUser::query($db),
        );
        self::assertSame(0, $model->id);
    }

    public async function testModelsCanBeRetrievedUsingAnExplicitClass(
    ): Awaitable<void> {
        $db = await self::seed(vec[1, 2, 3]);
        $request = self::request(dict['article_ids' => vec[1, 2, 1, 999]]);

        $models = await $request->models(
            'article_ids',
            Models\RelUser::query($db)->orderBy(#id),
        );
        self::assertSame(vec[1, 2], Vec\map($models, $model ==> $model->id));
    }

    public async function testModelsSupportsAnExplicitClassAndCallback(
    ): Awaitable<void> {
        $db = await self::seed(vec[1, 2, 3]);
        $request = self::request(dict['article_ids' => vec[1, 2, 3]]);

        $models = await $request->models(
            'article_ids',
            Models\RelUser::query($db)->orderBy(#id),
            $query ==> $query->where(#country_id, 1),
        );
        self::assertSame(vec[1, 3], Vec\map($models, $model ==> $model->id));
    }

    public async function testModelsReturnsAnEmptyListForMissingOrEmptyInput(
    ): Awaitable<void> {
        $db = await self::seed();
        foreach (
            vec[dict[], dict['ids' => null], dict['ids' => vec[]]] as $input
        ) {
            self::assertSame(
                vec[],
                await self::request($input)
                    ->models('ids', Models\RelUser::query($db)),
            );
        }
    }

    public async function testModelGroupsCallbackConditionsBeforeApplyingTheIdentifier(
    ): Awaitable<void> {
        $db = await self::seed(vec[1, 2]);
        $request = self::request(dict['blog_post_id' => 2]);

        // Without grouping, "country_id = 1 OR id = 99 AND id = 2" would
        // match the first user.
        self::assertNull(await $request->model(
            'blog_post_id',
            Models\RelUser::query($db),
            $query ==> $query->where(#country_id, 1)->orWhere(#id, 99),
        ));
    }

    public async function testModelsIgnoresNestedArrayInput(): Awaitable<void> {
        $db = await self::seed(vec[1, 2]);
        $request = self::request(
            dict['article_ids' => vec[1, vec[2], dict['id' => 2]]],
        );

        $models =
            await $request->models('article_ids', Models\RelUser::query($db));
        self::assertSame(vec[1], Vec\map($models, $model ==> $model->id));
    }

    public async function testModelOrFailGroupsCallbackConditionsBeforeApplyingTheIdentifier(
    ): Awaitable<void> {
        $db = await self::seed(vec[1, 2]);
        $request = self::request(dict['blog_post_id' => 2]);
        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $request->modelOrFail(
                'blog_post_id',
                Models\RelUser::query($db),
                $query ==> $query->where(#country_id, 1)->orWhere(#id, 99),
            ),
        );
    }

    public async function testModelsGroupsCallbackConditionsBeforeApplyingTheIdentifiers(
    ): Awaitable<void> {
        $db = await self::seed(vec[1, 2]);
        $request = self::request(dict['blog_post_ids' => vec[2]]);
        $models = await $request->models(
            'blog_post_ids',
            Models\RelUser::query($db),
            $query ==> $query->where(#country_id, 1)->orWhere(#country_id, 2),
        );
        self::assertSame(vec[2], Vec\map($models, $model ==> $model->id));
    }

    private static function request(
        dict<arraykey, mixed> $input,
    ): FormRequestModelStub {
        return FormRequest::createFrom(
            Request::create('/', 'POST', $input),
            new FormRequestModelStub(),
        );
    }

    // Users with the given IDs; odd IDs (and zero) are in country 1, even
    // ones in country 2.
    private static async function seed(
        vec<int> $ids = vec[1, 2],
    ): Awaitable<Connection> {
        $db = await eloquent_database();
        foreach ($ids as $id)
            await Models\RelUser::create(
                shape(
                    'id' => $id,
                    'email' => 'user'.(string)$id.'@laravel.com',
                    'country_id' => $id % 2 === 0 && $id !== 0 ? 2 : 1,
                    'position_id' => 0,
                ),
                $db,
            );
        return $db;
    }
}

final class FormRequestModelStub extends FormRequest<null> {
    <<__Override>>
    public function validate(Request $_request): null {
        return null;
    }
}

<<__EntryPoint>>
async function laravel_foundation_form_request_model_test(): Awaitable<void> {
    await (new FoundationFormRequestModelTest())->run();
}
