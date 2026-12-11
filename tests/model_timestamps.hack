namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use type HH\Lib\Ref;
use type Illuminate\Database\Eloquent\Relations\HasMany;

final class TimestampedUser extends Models\Users {
    const bool TIMESTAMPS = true;
    const ?string CREATED_AT = 'bio';
    const ?string UPDATED_AT = 'name';

    public Hacklar\Clock $clock;
    public Ref<vec<(string, ?string)>> $events;
    public Ref<?int> $scoreOnUpdate;

    public function __construct(
        Hacklar\Executor $db,
        ?Models\UsersInsert $attributes = null,
    ) {
        parent::__construct($db, $attributes);
        $this->clock = new Hacklar\Clock('UTC', 1704067200);
        $this->events = new Ref(vec[]);
        $this->scoreOnUpdate = new Ref(null);
    }

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        return $this->clock->now();
    }

    <<__Override>>
    protected async function fireModelEvent(
        string $event,
        bool $_halt = true,
    ): Awaitable<Hacklar\EventDecision> {
        $this->events->value[] =
            tuple($event, ($this->getAttributes()['name'] ?? null) as ?string);
        $score = $this->scoreOnUpdate->value;
        if ($event === 'updating' && $score is nonnull)
            $this->setAttribute(#score, $score);
        return Hacklar\EventDecision::allow();
    }
}

final class TimestampedPost extends Models\Posts {
    const bool TIMESTAMPS = true;
    const ?string UPDATED_AT = 'metadata';

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        return new \DateTimeImmutable('2024-01-02T00:00:00Z');
    }
}

<<__EntryPoint>>
async function model_timestamp_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(40) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0, CONSTRAINT users_score_nonnegative CHECK (score >= 0))',
        ));
        $legacy = new Models\Users($db);
        $legacyTouched = await $legacy->touch();
        $legacyQuietlyTouched = await $legacy->touchQuietly();
        invariant(
            !$legacy->usesTimestamps() &&
                !$legacyTouched &&
                !$legacyQuietlyTouched,
            'Generated tables without timestamp columns disable automatic writes',
        );
        $user = new TimestampedUser($db);
        $user->id = 1;
        $user->email = 'stamped@example.test';
        $initial = '2024-01-01 00:00:00';
        invariant(
            $user->getQualifiedCreatedAtColumn() === 'users.bio' &&
                $user->getQualifiedUpdatedAtColumn() === 'users.name' &&
                $user->freshTimestampString() === $initial,
            'Timestamp columns and clock follow the model configuration',
        );
        invariant(
            await $user->save() &&
                $user->getAttribute(#bio) === $initial &&
                $user->getAttribute(#name) === $initial &&
                $user->events->value ===
                    vec[
                        tuple('saving', null),
                        tuple('creating', null),
                        tuple('created', $initial),
                        tuple('saved', $initial),
                    ],
            'Insert fills omitted timestamps after the creating event',
        );
        $user->clock->advance(60);
        $user->events->value = vec[];
        $cleanTime = '2024-01-01 00:01:00';
        invariant(
            await $user->save() &&
                $user->name === $cleanTime &&
                $user->bio === $initial &&
                $user->events->value ===
                    vec[
                        tuple('saving', $initial),
                        tuple('updating', $initial),
                        tuple('updated', $cleanTime),
                        tuple('saved', $cleanTime),
                    ],
            'Saving an attached model advances its updated timestamp even when clean',
        );
        $user->clock->advance(60);
        $user->events->value = vec[];
        $updated = '2024-01-01 00:02:00';
        invariant(
            await $user->update(shape('score' => 5)) &&
                $user->getAttribute(#bio) === $initial &&
                $user->getAttribute(#name) === $updated &&
                \HH\Lib\C\count($user->getChanges()) === 2 &&
                ($user->getChanges()['name'] ?? null) === $updated &&
                Hacklar\Value::integer($user->getChanges()['score'] ?? null) ===
                    5 &&
                $user->events->value ===
                    vec[
                        tuple('saving', $cleanTime),
                        tuple('updating', $cleanTime),
                        tuple('updated', $updated),
                        tuple('saved', $updated),
                    ],
            'A partial update timestamps the write after the updating event',
        );
        $user->clock->advance(60);
        $user->scoreOnUpdate->value = 5;
        $afterHook = '2024-01-01 00:03:00';
        invariant(
            await $user->update(shape('score' => 99)) &&
                $user->getAttribute(#score) === 5 &&
                $user->getChanges() === dict['name' => $afterHook],
            'Timestamping precedes the final check for changes after updating hooks',
        );
        $user->scoreOnUpdate->value = null;
        $user->clock->advance(60);
        $explicit = '2020-01-01 00:00:00';
        $user->setCreatedAt('2010-03-04');
        $user->setUpdatedAt($explicit);
        $savedTime = '2024-01-01 00:04:00';
        invariant(
            await $user->save() &&
                $user->name === $savedTime &&
                $user->getAttribute(#name) === $savedTime &&
                $user->bio === $initial,
            'Save uses the clock for updated_at and reloads the unchanged created_at',
        );
        invariant(
            await $user->update(shape('name' => $explicit)) &&
                $user->name === $explicit,
            'A partial update honors its explicitly supplied updated_at',
        );
        $backdated = new TimestampedUser($db);
        $backdated->id = 2;
        $backdated->email = 'backdated@example.test';
        $backdated->setCreatedAt('2010-03-04');
        $backdated->setUpdatedAt(
            new \DateTimeImmutable('2011-04-05T00:00:00Z'),
        );
        invariant(
            await $backdated->save() &&
                $backdated->bio === '2010-03-04 00:00:00' &&
                $backdated->name === '2011-04-05 00:00:00',
            'Insert formats and preserves explicitly supplied creation and update dates',
        );
        concurrent {
            $inside = await Models\Users::withoutTimestamps(async () ==> {
                await \HH\Asio\usleep(10);
                invariant(
                    Models\Users::isIgnoringTimestamps(nameof TimestampedUser),
                    'A specific model class can be checked against the active suppression',
                );
                $usesTimestamps = $user->usesTimestamps();
                $touched = await $user->touch();
                return $usesTimestamps || $touched;
            });
            $outside = await async {
                await \HH\Asio\usleep(10);
                return $user->usesTimestamps();
            };
        }
        invariant(
            !$inside && $outside,
            'Timestamp suppression applies only within the callback, including subclasses',
        );
        await TimestampedUser::withoutTimestamps(async () ==> {
            await $user->update(shape('score' => 6));
            invariant(
                $user->getAttribute(#name) === $explicit,
                'Suppression skips timestamping real updates',
            );
        });
        invariant(
            await $user->touch(),
            'Touch persists an update without other changes',
        );
        $persisted = await TimestampedUser::find(1, $db);
        invariant(
            $persisted is nonnull &&
                $persisted->getAttribute(#bio) === $initial &&
                $persisted->getAttribute(#name) === $savedTime &&
                $persisted->getAttribute(#score) === 6,
            'Timestamp and suppressed writes persist on the database',
        );
        await bulk_timestamped_updates($user);
        await scoped_bulk_touch($user);
        await relation_timestamped_updates($user);
        await quiet_instance_touch($user);
        echo "Eloquent model timestamps passed\n";
    } finally {
        await $db->close();
    }
}

async function bulk_timestamped_updates(
    TimestampedUser $user,
): Awaitable<void> {
    $db = $user->getConnection();
    $user->clock->advance(60);
    $user->events->value = vec[];
    $registered = TimestampedUser::getAllGlobalScopes();
    TimestampedUser::addGlobalScope('named-rows', $query ==> {
        $query->where(#id, 1);
    });
    try {
        $query = $user->newQuery()->whereIn(#id, vec[1, 2]);
        $affected = await $query->update(shape('score' => 8));
        $updated = await Models\Users::query($db)->findOrFail(1);
        $other = await Models\Users::query($db)->findOrFail(2);
        invariant(
            $affected === 1 &&
                $updated->name === '2024-01-01 00:05:00' &&
                $updated->score === 8 &&
                $updated->bio === '2024-01-01 00:00:00' &&
                $other->name === '2011-04-05 00:00:00' &&
                $user->name === '2024-01-01 00:04:00' &&
                $user->events->value === vec[],
            'Bulk updates use the query model clock and global scopes without changing the attached instance',
        );

        $affected = await TimestampedUser::withoutTimestamps(async () ==> {
            await $query->update(shape('score' => 9));
            $unchanged = await Models\Users::query($db)->findOrFail(1);
            invariant(
                $unchanged->name === '2024-01-01 00:05:00' &&
                    $unchanged->score === 9,
                'A query built outside the suppression honors it at execution',
            );
            return await $query->update(shape('name' => '2012-03-04 00:00:00'));
        });
        $supplied = await Models\Users::query($db)->findOrFail(1);
        invariant(
            $affected === 1 && $supplied->name === '2012-03-04 00:00:00',
            'An explicit query timestamp survives timestamp suppression',
        );
    } finally {
        TimestampedUser::setAllGlobalScopes($registered);
    }

    // MySQL cannot reopen the temporary table in the write subquery.
    if ($db->dialect() === Hacklar\Dialect::SQLITE) {
        $limited = await $user->newQuery()
            ->orderBy(#id, Hacklar\Direction::DESC)
            ->limit(1)
            ->update(shape());
        $first = await Models\Users::query($db)->findOrFail(1);
        $last = await Models\Users::query($db)->findOrFail(2);
        invariant(
            $limited === 1 &&
                $first->name === '2012-03-04 00:00:00' &&
                $last->name === '2024-01-01 00:05:00',
            'An ordered limited update can write only the implicit timestamp',
        );
    }
}

async function scoped_bulk_touch(TimestampedUser $user): Awaitable<void> {
    $db = $user->getConnection();
    $registered = TimestampedUser::getAllGlobalScopes();
    $scopeCalls = new Ref(0);
    TimestampedUser::addGlobalScope('touchable', $query ==> {
        $scopeCalls->value++;
        $query->where(#id, 1);
    });
    try {
        $query = $user->newQuery()->whereIn(#id, vec[1, 2]);
        $untouched = await Models\Users::query($db)->findOrFail(2);
        $user->events->value = vec[];
        $user->clock->advance(60);
        $affected = await $query->touch();
        $row = await Models\Users::query($db)->findOrFail(1);
        $other = await Models\Users::query($db)->findOrFail(2);
        invariant(
            $affected === 1 &&
                $scopeCalls->value === 1 &&
                $row->name === '2024-01-01 00:06:00' &&
                $row->bio === '2024-01-01 00:00:00' &&
                $other->name === $untouched->name &&
                $other->bio === $untouched->bio &&
                $user->name === '2024-01-01 00:04:00' &&
                $user->events->value === vec[],
            'Default bulk touch writes the model clock with one application of scopes',
        );

        $user->clock->advance(60);
        list($suppressed, $explicit) = await TimestampedUser::withoutTimestamps(
            async () ==> {
                $default = await $query->touch();
                $label = await $query->touch(#bio);
                return tuple($default, $label);
            },
        );
        $row = await Models\Users::query($db)->findOrFail(1);
        invariant(
            $suppressed is null &&
                $explicit === 1 &&
                $scopeCalls->value === 2 &&
                $row->bio === '2024-01-01 00:07:00' &&
                $row->name === '2024-01-01 00:06:00' &&
                $user->events->value === vec[],
            'An explicit label touches only its field during timestamp suppression',
        );

        $user->clock->advance(60);
        $nonNullable = await TimestampedUser::withoutTimestamps(
            () ==> $query->touch(#name),
        );
        $row = await Models\Users::query($db)->findOrFail(1);
        invariant(
            $nonNullable === 1 &&
                $row->name === '2024-01-01 00:08:00' &&
                $row->bio === '2024-01-01 00:07:00',
            'An explicit non-nullable string label keeps the other timestamp',
        );

        $empty = await (clone $query)->where(#id, 2)->touch();
        $unconfigured = await Models\Users::query($db)->touch();
        invariant(
            $empty === 0 && $unconfigured is null && $scopeCalls->value === 4,
            'Bulk touch distinguishes zero rows from a missing timestamp setting',
        );
    } finally {
        TimestampedUser::setAllGlobalScopes($registered);
    }
    try {
        await Models\NoteLinks::query($db)->touch(#linked_type);
        invariant_violation('A model with skip_update cannot touch columns');
    } catch (\InvalidArgumentException $error) {
        invariant(
            \HH\Lib\Str\contains($error->getMessage(), 'linked_type'),
            'Touch rejects a column excluded from generated writes',
        );
    }
}

async function relation_timestamped_updates(
    TimestampedUser $user,
): Awaitable<void> {
    $db = $user->getConnection();
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
    ));
    await Models\Posts::insertMany(
        vec[
            shape('id' => 1, 'user_id' => 1, 'title' => 'First'),
            shape('id' => 2, 'user_id' => 2, 'title' => 'Second'),
        ],
        $db,
    );
    $related = new TimestampedPost($db);
    $relation = new HasMany<
        Models\PostsFields,
        Models\Posts,
        Models\PostsRelations,
        TimestampedUser,
        Models\PostsQuery,
        int,
        nothing,
    >(
        $related->newQuery(),
        $user,
        Models\PostsFields::user_id,
        'id',
        () ==> $user->getKey(),
        null,
        $post ==> {
            $post->setAttribute(#user_id, $user->getKey() as nonnull);
        },
        $post ==> $post->save(),
    );
    $updated = await $relation->getQuery()->update(shape('title' => 'Updated'));
    $post = await Models\Posts::query($db)->findOrFail(1);
    $other = await Models\Posts::query($db)->findOrFail(2);
    invariant(
        $updated === 1 &&
            $post->title === 'Updated' &&
            $post->metadata === '2024-01-02 00:00:00' &&
            $other->metadata is null,
        'Relation updates timestamp the matching child rows only',
    );
    $explicit = await $relation->getQuery()->update(shape('metadata' => null));
    $cleared = await Models\Posts::query($db)->findOrFail(1);
    invariant(
        $explicit === 1 && $cleared->metadata is null,
        'An explicitly supplied null update timestamp is preserved',
    );
}

async function quiet_instance_touch(TimestampedUser $user): Awaitable<void> {
    $db = $user->getConnection();
    $alias = $user;
    $created = '2013-04-05 00:00:00';
    await Models\Users::query($db)->where(#id, 1)
        ->update(shape('bio' => $created));
    $stale = $alias->bio;
    $user->clock->advance(60);
    $user->score = 17;
    $user->events->value = vec[];
    $touched = await $user->touchQuietly();
    $stored = await Models\Users::query($db)->findOrFail(1);
    invariant(
        $touched &&
            $stored->name === '2024-01-01 00:09:00' &&
            $stored->score === 17 &&
            $stale !== $created &&
            $alias->bio === $created &&
            $alias->name === $stored->name &&
            !$alias->isDirty() &&
            $user->events->value === vec[],
        'Quiet touch saves the model clock and pending fields and refreshes the same instance',
    );

    $user->clock->advance(60);
    $user->score = -1;
    try {
        await $user->touchQuietly();
        invariant_violation('Quiet touch must propagate a database failure');
    } catch (\Exception $error) {
        invariant(
            ($error is \PDOException || $error is \AsyncMysqlQueryException) &&
                \HH\Lib\Str\contains(
                    $error->getMessage(),
                    'users_score_nonnegative',
                ),
            'Quiet touch preserves the database constraint error',
        );
    }
    $unchanged = await Models\Users::query($db)->findOrFail(1);
    invariant(
        $unchanged->name === $stored->name &&
            $unchanged->score === 17 &&
            $user->events->value === vec[],
        'The failed quiet touch leaves the stored row and event trace unchanged',
    );

    $user->score = 18;
    $touched = await $user->touch();
    invariant(
        $touched &&
            $user->name === '2024-01-01 00:10:00' &&
            \HH\Lib\Vec\map($user->events->value, $event ==> $event[0]) ===
                vec['saving', 'updating', 'updated', 'saved'],
        'A subsequent ordinary touch dispatches events',
    );

    // Laravel's touch($attribute) sets the given column to the current time
    // and saves, which also refreshes updated_at.
    $user->clock->advance(60);
    $touched = await $user->touch(#email);
    $stored = await Models\Users::query($db)->findOrFail(1);
    invariant(
        $touched &&
            $user->email === '2024-01-01 00:11:00' &&
            $stored->email === '2024-01-01 00:11:00' &&
            $stored->name === '2024-01-01 00:11:00',
        'Touch with an attribute stamps that column',
    );
}
