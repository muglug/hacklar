namespace Lara\Test;

use namespace App\Models;
use namespace Lara;
use type HH\Lib\Ref;

final class TimestampedUser extends Models\Users {
    const bool TIMESTAMPS = true;
    const ?string CREATED_AT = 'bio';
    const ?string UPDATED_AT = 'name';

    public Lara\Clock $clock;
    public Ref<vec<(string, ?string)>> $events;
    public Ref<?int> $scoreOnUpdate;

    public function __construct(
        Lara\Executor $db,
        ?Models\UsersInsert $attributes = null,
    ) {
        parent::__construct($db, $attributes);
        $this->clock = new Lara\Clock('UTC', 1704067200);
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
    ): Awaitable<Lara\EventDecision> {
        $this->events->value[] =
            tuple($event, ($this->getAttributes()['name'] ?? null) as ?string);
        $score = $this->scoreOnUpdate->value;
        if ($event === 'updating' && $score is nonnull)
            $this->setAttribute(#score, $score);
        return Lara\EventDecision::allow();
    }
}

<<__EntryPoint>>
async function model_timestamp_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        await $db->execute(Lara\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(40) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        $legacy = new Models\Users($db);
        $legacyTouched = await $legacy->touch();
        invariant(
            !$legacy->usesTimestamps() && !$legacyTouched,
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
                Lara\Value::integer($user->getChanges()['score'] ?? null) ===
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
        $persisted = await TimestampedUser::find($db, 1);
        invariant(
            $persisted is nonnull &&
                $persisted->getAttribute(#bio) === $initial &&
                $persisted->getAttribute(#name) === $savedTime &&
                $persisted->getAttribute(#score) === 6,
            'Timestamp and suppressed writes persist on the database',
        );
        echo "Eloquent model timestamps passed\n";
    } finally {
        await $db->close();
    }
}
