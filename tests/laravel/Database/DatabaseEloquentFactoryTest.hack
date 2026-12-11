namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Factories\{Factory, Sequence};

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentFactoryTest.php.
 *
 * Hack-forced differences:
 * - The factories (tests/laravel/Database/EloquentFixtures.hack) are typed
 *   over the generated RelUser, RelPost and RelTag models; Faker is not
 *   available, so definitions number their records.
 * - make() and create() return an Eloquent Collection even for one model;
 *   makeOne() and createOne() return the model. Both are awaited.
 * - has(), for() and hasAttached() take the generated relation labels;
 *   the magic hasPosts()/forUser() methods are left out.
 * - state() takes attributes or a Sequence; callback states use
 *   stateUsing().
 *
 * Left out:
 * - The closure-attribute cases (test_expanded_closure_*): attribute
 *   values are scalars, models or factories; stateUsing() derives values.
 * - The morph-to and morph-many cases and the pending-attribute cases:
 *   morph relations are not factory relations here.
 * - test_resolve_nested_model_factories, test_resolve_nested_model_name_*,
 *   test_resolve_non_app_nested_model_factories,
 *   test_factory_model_names_correct and test_factory_global_model_resolver:
 *   factories name their model; there is no name guessing.
 * - test_dynamic_has_and_for_methods, test_dynamic_has_methods_*,
 *   test_can_be_macroable and the trashed() state cases: magic methods.
 * - test_factory_can_insert's upper_case_name accessor, and
 *   test_factory_can_insert_with_hidden and _with_array_casts: the fixture
 *   models have no hidden or array-cast columns or appended accessors.
 * - test_belongs_to_many_relationship_with_pivot_json_column/_arrays and
 *   test_relation_can_be_loaded_before_model_is_created: pivot casts and
 *   touching owners are not factory concerns here.
 */
final class DatabaseEloquentFactoryTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Factory::flushState();
    }

    public async function test_basic_model_can_be_created(): Awaitable<void> {
        await eloquent_database();
        $user = await RelUserFactory::new()->createOne();
        self::assertTrue($user->exists);
        $user = await RelUserFactory::new()
            ->createOne(dict['email' => 'taylor@laravel.com']);
        self::assertSame('taylor@laravel.com', $user->email);
        $users = await RelUserFactory::new()->createMany(vec[
            dict['email' => 'taylor@laravel.com'],
            dict['email' => 'other@laravel.com'],
        ]);
        self::assertCount(2, $users);
        $users = await RelUserFactory::times(10)->create();
        self::assertCount(10, $users);
    }

    public async function test_make_creates_unpersisted_model_instance(
    ): Awaitable<void> {
        await eloquent_database();
        $user = await RelUserFactory::new()->makeOne();
        self::assertFalse($user->exists);
        $user = await RelUserFactory::new()
            ->makeOne(dict['email' => 'taylor@laravel.com']);
        self::assertSame('taylor@laravel.com', $user->email);
        self::assertSame(
            0,
            await Models\RelUser::query($user->getConnection())->count(),
        );
    }

    public async function test_make_many_creates_unpersisted_model_instances(
    ): Awaitable<void> {
        await eloquent_database();
        $users = await RelUserFactory::new()->makeMany(vec[
            dict['email' => 'a@laravel.com'],
            dict['email' => 'b@laravel.com'],
        ]);
        self::assertCount(2, $users);
        self::assertFalse($users->offsetGet(0)->exists);
        self::assertSame('b@laravel.com', $users->offsetGet(1)->email);
    }

    public async function test_basic_model_attributes_can_be_created(
    ): Awaitable<void> {
        await eloquent_database();
        $user = await RelUserFactory::new()->raw();
        self::assertTrue(C\contains_key($user, 'email'));
        $user = await RelUserFactory::new()
            ->raw(dict['email' => 'taylor@laravel.com']);
        self::assertSame('taylor@laravel.com', ($user['email'] ?? null));
    }

    public async function test_expanded_model_attributes_can_be_created(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $post = await RelPostFactory::new()->raw();
        self::assertTrue(($post['user_id'] ?? null) is int);
        self::assertSame(1, await Models\RelUser::query($db)->count());
        $post = await RelPostFactory::new()->raw(dict['title' => 'Test Title']);
        self::assertSame('Test Title', ($post['title'] ?? null));
    }

    public async function test_lazy_model_attributes_can_be_created(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $create = RelUserFactory::new()->lazy();
        self::assertSame(0, await Models\RelUser::query($db)->count());
        $users = await $create();
        self::assertCount(1, $users);
        self::assertSame(1, await Models\RelUser::query($db)->count());
    }

    public async function test_multiple_model_attributes_can_be_created(
    ): Awaitable<void> {
        await eloquent_database();
        $users = await RelUserFactory::new()->count(10)->make();
        self::assertCount(10, $users);
    }

    public async function test_model_attributes_can_be_created_with_a_count_of_zero(
    ): Awaitable<void> {
        await eloquent_database();
        self::assertCount(0, await RelUserFactory::new()->count(0)->make());
    }

    public async function test_after_creating_and_making_callbacks_are_called(
    ): Awaitable<void> {
        await eloquent_database();
        $made = new \HH\Lib\Ref(vec<Models\RelUser>[]);
        $created = new \HH\Lib\Ref(vec<Models\RelUser>[]);
        $user = await RelUserFactory::new()
            ->afterMaking($user ==> {
                $made->value[] = $user;
            })
            ->afterCreating(($user, $_) ==> {
                $created->value[] = $user;
            })
            ->createOne();
        self::assertSame(vec[$user], $made->value);
        self::assertSame(vec[$user], $created->value);
    }

    public async function test_without_after_making_removes_callbacks(
    ): Awaitable<void> {
        await eloquent_database();
        $called = new \HH\Lib\Ref(false);
        await RelUserFactory::new()
            ->afterMaking($_ ==> {
                $called->value = true;
            })
            ->withoutAfterMaking()
            ->makeOne();
        self::assertFalse($called->value);
    }

    public async function test_without_after_creating_removes_callbacks(
    ): Awaitable<void> {
        await eloquent_database();
        $called = new \HH\Lib\Ref(false);
        await RelUserFactory::new()
            ->afterCreating(($_, $_) ==> {
                $called->value = true;
            })
            ->withoutAfterCreating()
            ->createOne();
        self::assertFalse($called->value);
    }

    public async function test_has_many_relationship(): Awaitable<void> {
        $db = await eloquent_database();
        $users = await RelUserFactory::times(10)
            ->has(RelPostFactory::times(3), #posts)
            ->create();
        self::assertCount(10, $users);
        self::assertSame(30, await Models\RelPost::query($db)->count());
        $user = $users->offsetGet(0);
        self::assertCount(3, await $user->posts()->getResults());
        // The posts' users came from the parent, not the post factory.
        self::assertSame(10, await Models\RelUser::query($db)->count());
    }

    public async function test_belongs_to_relationship(): Awaitable<void> {
        $db = await eloquent_database();
        $posts = await RelPostFactory::times(3)
            ->for(
                RelUserFactory::new(dict['email' => 'taylor@laravel.com']),
                #user,
            )
            ->create();
        self::assertCount(3, $posts);
        self::assertSame(1, await Models\RelUser::query($db)->count());
        $user = await $posts->offsetGet(0)->user()->getResults();
        self::assertSame('taylor@laravel.com', $user?->email);
        self::assertSame(
            1,
            C\count(Vec\unique(Vec\map($posts, $post ==> $post->user_id))),
        );
    }

    public async function test_belongs_to_relationship_with_existing_model_instance(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $user = await RelUserFactory::new()->createOne();
        $posts = await RelPostFactory::times(3)
            ->for(RelUserFactory::new(), #user, $user)
            ->create();
        self::assertCount(3, $posts);
        self::assertSame(1, await Models\RelUser::query($db)->count());
        foreach ($posts as $post)
            self::assertSame($user->id, $post->user_id);
    }

    public async function test_belongs_to_many_relationship(): Awaitable<void> {
        $db = await eloquent_database();
        $posts = await RelPostFactory::times(3)
            ->hasAttached(
                RelTagFactory::times(2),
                #tags,
                dict['flag' => 'admin'],
            )
            ->create();
        self::assertCount(3, $posts);
        self::assertSame(6, await Models\RelTag::query($db)->count());
        $tags = await $posts->offsetGet(0)->tags()->getResults();
        self::assertCount(2, $tags);
        self::assertSame(
            vec['admin', 'admin'],
            Vec\map(
                await $db->select(
                    \Hacklar\Sql::raw('SELECT flag FROM rel_post_tag WHERE ')
                        ->then(\Hacklar\Sql::compare(
                            'post_id',
                            \Hacklar\Comparison::EQ,
                            $posts->offsetGet(0)->id,
                        )),
                ),
                $row ==> $row['flag'] ?? null,
            ),
        );
    }

    public async function test_belongs_to_many_relationship_with_existing_model_instances(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $tags = await RelTagFactory::times(4)->create();
        await RelPostFactory::times(2)
            ->hasAttachedUsing(
                RelTagFactory::new(),
                #tags,
                $_ ==> dict['flag' => 'admin'],
                vec($tags),
            )
            ->create();
        self::assertSame(4, await Models\RelTag::query($db)->count());
        self::assertSame(
            8,
            \Hacklar\Value::integer(await $db->scalar(
                \Hacklar\Sql::raw('SELECT COUNT(*) FROM rel_post_tag'),
            )),
        );
    }

    public async function test_sequences(): Awaitable<void> {
        await eloquent_database();
        $users = await RelUserFactory::times(2)
            ->sequence(
                dict['email' => 'taylor@laravel.com'],
                dict['email' => 'abigail@laravel.com'],
            )
            ->create();
        self::assertSame('taylor@laravel.com', $users->offsetGet(0)->email);
        self::assertSame('abigail@laravel.com', $users->offsetGet(1)->email);

        $users = await RelUserFactory::times(3)
            ->state(Sequence::fromCallbacks(
                ($sequence, $_, $_) ==> dict[
                    'email' => 'index-'.$sequence->index.'@laravel.com',
                ],
            ))
            ->make();
        self::assertSame(
            vec[
                'index-0@laravel.com',
                'index-1@laravel.com',
                'index-2@laravel.com',
            ],
            Vec\map($users, $user ==> $user->email),
        );
    }

    public async function test_counted_sequence(): Awaitable<void> {
        await eloquent_database();
        $factory = RelUserFactory::new()->forEachSequence(
            dict['email' => 'taylor@laravel.com'],
            dict['email' => 'abigail@laravel.com'],
            dict['email' => 'dayle@laravel.com'],
        );
        $users = await $factory->make();
        self::assertCount(3, $users);
        self::assertSame('dayle@laravel.com', $users->offsetGet(2)->email);
    }

    public async function test_sequence_with_has_many_relationship(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await RelUserFactory::times(2)
            ->sequence(
                dict['email' => 'a@laravel.com'],
                dict['email' => 'b@laravel.com'],
            )
            ->has(
                RelPostFactory::times(3)->sequence(
                    dict['title' => 'One'],
                    dict['title' => 'Two'],
                ),
                #posts,
            )
            ->create();
        self::assertSame(
            vec['One', 'Two', 'One'],
            await Models\RelPost::query($db)->orderBy(#id)
                ->limit(3)
                ->pluck(#title),
        );
    }

    public async function test_cross_join_sequences(): Awaitable<void> {
        await eloquent_database();
        $users = await RelUserFactory::times(4)
            ->crossJoinSequence(
                vec[dict['country_id' => 1], dict['country_id' => 2]],
                vec[dict['position_id' => 10], dict['position_id' => 20]],
            )
            ->make();
        self::assertSame(
            vec[tuple(1, 10), tuple(1, 20), tuple(2, 10), tuple(2, 20)],
            Vec\map(
                $users,
                $user ==> tuple($user->country_id, $user->position_id),
            ),
        );
    }

    public async function test_model_has_factory(): Awaitable<void> {
        await eloquent_database();
        self::assertInstanceOf(
            EleAttributedItemFactory::class,
            Models\EleAttributedItem::factory(),
        );
        $items =
            await Models\EleAttributedItem::factory(3, dict['secret' => 's'])
                ->make();
        self::assertCount(3, $items);
        self::assertInstanceOf(
            EleItemCollection::class,
            $items->offsetGet(0)->newCollection(),
        );
        self::assertCount(
            3,
            $items->offsetGet(0)->newCollection(vec($items->all())),
        );
        self::assertSame('s', $items->offsetGet(2)->secret);
    }

    public async function test_factory_can_conditionally_execute_code(
    ): Awaitable<void> {
        await eloquent_database();
        $user = await RelUserFactory::new()
            ->when(
                true,
                ($factory, $_) ==> $factory->set('email', 'when@laravel.com'),
            )
            ->unless(
                true,
                ($factory, $_) ==> $factory->set('email', 'unless@laravel.com'),
            )
            ->makeOne();
        self::assertSame('when@laravel.com', $user->email);
    }

    public async function test_model_instances_can_be_used_in_place_of_nested_factories(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $user = await RelUserFactory::new()->createOne();
        $post =
            await RelPostFactory::new()->createOne(dict['user_id' => $user]);
        self::assertSame($user->id, $post->user_id);
        self::assertSame(1, await Models\RelUser::query($db)->count());
    }

    public async function test_for_method_recycles_models(): Awaitable<void> {
        $db = await eloquent_database();
        $user = await RelUserFactory::new()->createOne();
        $posts = await RelPostFactory::times(3)->recycle($user)->create();
        self::assertSame(1, await Models\RelUser::query($db)->count());
        foreach ($posts as $post)
            self::assertSame($user->id, $post->user_id);
    }

    public async function test_multiple_models_can_be_provided_to_recycle(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $users = await RelUserFactory::times(3)->create();
        await RelPostFactory::times(10)->recycle($users)->create();
        self::assertSame(3, await Models\RelUser::query($db)->count());
    }

    public async function test_no_models_can_be_provided_to_recycle(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await RelPostFactory::new()->recycle(vec[])->createOne();
        self::assertSame(1, await Models\RelUser::query($db)->count());
    }

    public async function test_factory_can_insert(): Awaitable<void> {
        $db = await eloquent_database();
        $users = await RelUserFactory::times(2)->create();
        await RelPostFactory::times(5)
            ->recycle($users)
            ->state(dict['title' => 'hello'])
            ->insert();
        $posts =
            await Models\RelPost::query($db)->where(#title, 'hello')->get();
        self::assertCount(5, $posts);
        $ids = Vec\map($users->all(), $user ==> $user->id);
        foreach ($posts as $post)
            self::assertContains($post->user_id, $ids);
        self::assertSame(2, await Models\RelUser::query($db)->count());
    }

    public async function test_factory_can_insert_zero_models(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await RelPostFactory::new()->count(0)->insert();
        self::assertSame(0, await Models\RelPost::query($db)->count());
    }

    public async function test_can_disable_relationships(): Awaitable<void> {
        await eloquent_database();
        $post = await RelPostFactory::new()->withoutParents()->makeOne();
        self::assertNull($post->getAttributes()['user_id'] ?? null);
    }

    public async function test_can_disable_relationships_explicitly_by_attribute_name(
    ): Awaitable<void> {
        await eloquent_database();
        $post = await RelPostFactory::new()
            ->withoutParents(vec['user_id'])
            ->makeOne();
        self::assertNull($post->getAttributes()['user_id'] ?? null);
    }

    public async function test_can_disable_relationships_explicitly_by_model_name(
    ): Awaitable<void> {
        await eloquent_database();
        $post = await RelPostFactory::new()
            ->withoutParents(vec[Models\RelUser::class])
            ->makeOne();
        self::assertNull($post->getAttributes()['user_id'] ?? null);
    }

    public async function test_can_default_to_without_parents(
    ): Awaitable<void> {
        await eloquent_database();
        Factory::dontExpandRelationshipsByDefault();
        $post = await RelPostFactory::new()->makeOne();
        self::assertNull($post->getAttributes()['user_id'] ?? null);
        Factory::expandRelationshipsByDefault();
        $post = await RelPostFactory::new()->makeOne();
        self::assertNotNull($post->getAttributes()['user_id'] ?? null);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_factory_test(): Awaitable<void> {
    await (new DatabaseEloquentFactoryTest())->run();
}
