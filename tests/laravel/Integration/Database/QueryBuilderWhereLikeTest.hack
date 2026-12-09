namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/QueryBuilderWhereLikeTest.php.
 *
 * DB::table('users') becomes the query of the fixture DbtLikeUser over an
 * in-memory SQLite database, and the rows its models.
 */
final class QueryBuilderWhereLikeTest extends TestCase {
    public async function testWhereLike(): Awaitable<void> {
        $db = await self::seed();
        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, 'john.doe@example.com')
            ->get();
        self::assertCount(1, $users);
        self::assertSame('John.Doe@example.com', $users[0]->email);

        self::assertSame(
            4,
            await Models\DbtLikeUser::query($db)
                ->whereNotLike(#email, 'john.doe@example.com')
                ->count(),
        );
    }

    public async function testWhereLikeWithPercentWildcard(): Awaitable<void> {
        $db = await self::seed();
        self::assertSame(
            5,
            await Models\DbtLikeUser::query($db)
                ->whereLike(#email, '%@example.com')
                ->count(),
        );
        self::assertSame(
            2,
            await Models\DbtLikeUser::query($db)
                ->whereNotLike(#email, '%Doe%')
                ->count(),
        );

        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, 'john%')
            ->get();
        self::assertCount(1, $users);
        self::assertSame('John.Doe@example.com', $users[0]->email);
    }

    public async function testWhereLikeWithUnderscoreWildcard(
    ): Awaitable<void> {
        $db = await self::seed();
        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, '_a_e_%@example.com')
            ->get();
        self::assertCount(2, $users);
        self::assertSame('janedoe@example.com', $users[0]->email);
        self::assertSame('Dale.Doe@example.com', $users[1]->email);
    }

    public async function testWhereLikeCaseSensitive(): Awaitable<void> {
        $db = await self::seed();
        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, 'john.doe@example.com', true)
            ->get();
        self::assertCount(0, $users);

        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, 'tim.smith@example.com', true)
            ->get();
        self::assertCount(1, $users);
        self::assertSame('tim.smith@example.com', $users[0]->email);
        self::assertSame(
            5,
            await Models\DbtLikeUser::query($db)
                ->whereNotLike(#email, 'john.doe@example.com', true)
                ->count(),
        );
    }

    public async function testWhereLikeWithPercentWildcardCaseSensitive(
    ): Awaitable<void> {
        $db = await self::seed();
        self::assertSame(
            2,
            await Models\DbtLikeUser::query($db)
                ->whereLike(#email, '%Doe@example.com', true)
                ->count(),
        );
        self::assertSame(
            4,
            await Models\DbtLikeUser::query($db)
                ->whereNotLike(#email, '%smith%', true)
                ->count(),
        );

        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, '%Doe@example.com', true)
            ->get();
        self::assertCount(2, $users);
        self::assertSame('John.Doe@example.com', $users[0]->email);
        self::assertSame('Dale.Doe@example.com', $users[1]->email);
    }

    public async function testWhereLikeWithUnderscoreWildcardCaseSensitive(
    ): Awaitable<void> {
        $db = await self::seed();
        $users = await Models\DbtLikeUser::query($db)
            ->whereLike(#email, 'j__edoe@example.com', true)
            ->get();
        self::assertCount(1, $users);
        self::assertSame('janedoe@example.com', $users[0]->email);

        $users = await Models\DbtLikeUser::query($db)
            ->whereNotLike(#email, '%_oe@example.com', true)
            ->get();
        self::assertCount(2, $users);
        self::assertSame('Earl.Smith@example.com', $users[0]->email);
        self::assertSame('tim.smith@example.com', $users[1]->email);
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        await Models\DbtLikeUser::insertMany(
            vec[
                shape('name' => 'John Doe', 'email' => 'John.Doe@example.com'),
                shape('name' => 'Jane Doe', 'email' => 'janedoe@example.com'),
                shape('name' => 'Dale doe', 'email' => 'Dale.Doe@example.com'),
                shape(
                    'name' => 'Earl Smith',
                    'email' => 'Earl.Smith@example.com',
                ),
                shape(
                    'name' => 'tim smith',
                    'email' => 'tim.smith@example.com',
                ),
            ],
            $db,
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_query_builder_where_like_test(
): Awaitable<void> {
    await (new QueryBuilderWhereLikeTest())->run();
}
