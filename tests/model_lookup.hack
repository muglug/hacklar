namespace Lara\Test;

use type App\Models\{Posts, Users, UsersFields};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\{Builder, ModelNotFoundException};
use type Illuminate\Database\{
    MultipleRecordsFoundException,
    RecordsNotFoundException,
};
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\{Request, Response};
use type Lara\{Comparison, Executor, Sql};

final class LookupUser extends Users {}

function model_lookup_exception_metadata(): void {
    $missing = (new ModelNotFoundException())->setModel(nameof Users, 15);
    invariant(
        $missing->getModel() === nameof Users &&
            $missing->getIds() === vec[15] &&
            $missing->getMessage() ===
                'No query results for model ['.nameof Users.'] 15',
        'A missing model reports its class name and a single identifier',
    );
    $missing = $missing->setModel(nameof Posts, vec[2, 'published']);
    invariant(
        $missing->getModel() === nameof Posts &&
            $missing->getIds() === vec[2, 'published'] &&
            $missing->getMessage() ===
                'No query results for model ['.nameof Posts.'] 2, published',
        'Setting a missing model replaces the ordered identifiers and message',
    );
    $previous = new \Exception('source');
    $multiple = new MultipleRecordsFoundException(7, 22, $previous);
    invariant(
        $multiple->count === 7 &&
            $multiple->getCount() === 7 &&
            $multiple->getMessage() === '7 records were found.' &&
            $multiple->getCode() === 22 &&
            $multiple->getPrevious() === $previous,
        'The cardinality exception preserves its count and exception metadata',
    );
}

async function model_lookup_queries(Executor $db): Awaitable<void> {
    LookupUser::addGlobalScope(
        'visible',
        (Builder<UsersFields, Users> $query) ==> {
            $query->where(#score, 0, Comparison::GT);
        },
    );
    $first = await LookupUser::query($db)->orderBy(#id)->firstOrFail();
    $offsetFirst = await LookupUser::query($db)
        ->orderBy(#id)
        ->limit(10, 1)
        ->firstOrFail();
    $only = await LookupUser::query($db)->where(#score, 20)->sole();
    $offsetOnly = await LookupUser::query($db)
        ->orderBy(#id)
        ->limit(10, 2)
        ->sole();
    invariant(
        $first is LookupUser &&
            $first->id === 2 &&
            $offsetFirst->id === 3 &&
            $only->id === 4 &&
            $offsetOnly->id === 4,
        'First and sole lookups hydrate typed models with scope and offset',
    );

    try {
        await LookupUser::query($db)->where(#score, 0)->firstOrFail();
        invariant_violation('A scoped firstOrFail miss must throw');
    } catch (RecordsNotFoundException $error) {
        invariant(
            $error is ModelNotFoundException &&
                $error->getModel() === nameof LookupUser &&
                $error->getIds() === vec[] &&
                $error->getMessage() ===
                    'No query results for model ['.nameof LookupUser.'].',
            'A missing model reports its concrete subclass without assumed IDs',
        );
    }

    try {
        await LookupUser::query($db)->orderBy(#id)->limit(10, 3)->sole();
        invariant_violation('Sole must fail if no row follows the offset');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof LookupUser,
            'A zero-row sole lookup reports the affected model',
        );
    }

    try {
        await LookupUser::query($db)->orderBy(#id)->limit(1)->sole();
        invariant_violation('Sole must fail if at least two rows match');
    } catch (MultipleRecordsFoundException $error) {
        invariant(
            $error->getCount() === 2,
            'Sole fetches only the two rows needed to identify ambiguity',
        );
    }
}

async function model_lookup_relations(Executor $db): Awaitable<void> {
    $parent = await Users::query($db)->where(#id, 1)->firstOrFail();
    $relation = $parent->posts();
    $first = await $relation->firstOrFail();
    invariant(
        $first->user_id === 1,
        'Relation lookup preserves its constraint',
    );
    try {
        await $relation->sole();
        invariant_violation('Multiple related rows must fail sole');
    } catch (MultipleRecordsFoundException $error) {
        invariant($error->getCount() === 2, 'Relation sole checks ambiguity');
    }
    $relation->getQuery()->orderBy(#id)->limit(10, 1);
    $only = await $relation->sole();
    $author = await $only->author()->sole();
    invariant(
        $only->id === 12 && $author->id === 1,
        'Relation sole preserves offset and returns attached related models',
    );

    $empty = await Users::query($db)->where(#id, 2)->firstOrFail();
    try {
        await $empty->posts()->sole();
        invariant_violation('An empty relation must fail sole');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof Posts,
            'An empty relation names the related model',
        );
    }
}

async function model_lookup_http(Executor $db): Awaitable<void> {
    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->get(
                '/api/lookup/{kind}',
                async $request ==> {
                    $lookup = $request->path === '/api/lookup/missing'
                        ? Users::query($db)->where(#id, 99)->firstOrFail()
                        : Users::query($db)->sole();
                    $model = await $lookup;
                    return new Response(200, $model->name);
                },
            );
        })
        ->create();
    $missing = await $app->handle(new Request('GET', '/api/lookup/missing'));
    $ambiguous =
        await $app->handle(new Request('GET', '/api/lookup/ambiguous'));
    $generic = (new Handler())->handle(
        new Request('GET', '/api/lookup/missing'),
        new RecordsNotFoundException('Internal details'),
    );
    invariant(
        $missing->status === 404 &&
            $missing->body ===
                Response::json(dict[
                    'message' =>
                        'No query results for model ['.nameof Users.'].',
                ])->body &&
            $generic->status === 404 &&
            $generic->body === '{"message":"Not found."}' &&
            $ambiguous->status === 500 &&
            $ambiguous->body === '{"message":"Server Error"}',
        'Missing records render 404 while multiple matches remain server errors',
    );
}

<<__EntryPoint>>
async function test_model_lookup(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : SQLiteConnector::connect(':memory:')
    );
    try {
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        foreach (vec[0, 10, 10, 20] as $index => $score) {
            $id = $index + 1;
            await Users::insert($db, shape(
                'id' => $id,
                'name' => 'User '.$id,
                'email' => 'user'.$id.'@example.org',
                'score' => $score,
            ));
        }
        await Posts::insertMany($db, vec[
            shape('id' => 11, 'user_id' => 1, 'title' => 'First'),
            shape('id' => 12, 'user_id' => 1, 'title' => 'Second'),
            shape('id' => 13, 'user_id' => 3, 'title' => 'Other'),
        ]);

        model_lookup_exception_metadata();
        await model_lookup_queries($db);
        await model_lookup_relations($db);
        await model_lookup_http($db);
        echo "Model lookup exceptions passed\n";
    } finally {
        await $db->close();
    }
}
