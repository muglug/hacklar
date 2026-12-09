namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, Str};
use namespace Hacklar;
use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Attributes\Appends;
use type Illuminate\Database\Eloquent\Casts\Attribute;
use type Illuminate\Database\Eloquent\Concerns\{
    AttributeAccessor,
    AttributeSetter,
    CastColumns,
};
use type Illuminate\Support\ValidatedInput;

final class ObservedUser extends Models\Users {
    public vec<string> $events = vec[];
    public ?string $veto = null;
    public bool $restoreNameOnUpdate = false;

    <<__Override>>
    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<Hacklar\EventDecision> {
        $this->events[] = $event;
        if ($event === 'updating' && $this->restoreNameOnUpdate)
            $this->setAttribute(
                #name,
                ($this->getRawOriginal()['name'] ?? null) as string,
            );
        return $halt && $this->veto === $event
            ? Hacklar\EventDecision::veto()
            : Hacklar\EventDecision::allow();
    }
}

final class SnapshotUser extends Models\Users {
    public string $note = 'original';
    public vec<string> $tags = vec['original'];
}

final class VisibleUser extends Models\Users {
    const vec<string> HIDDEN = vec['email'];
    const vec<string> VISIBLE = vec['id', 'name', 'email'];
}

<<Appends(vec['label', 'contact', 'optional'])>>
abstract class AccessorUser extends Models\Users {
    protected vec<string> $appends = vec['stamp'];
    public int $privateReads = 0;

    public readonly function formattedName()[]: string {
        return Str\uppercase(\HH\Readonly\as_mut($this->name));
    }

    <<__Override>>
    protected function attributeAccessors(): dict<string, (function(): mixed)> {
        return dict[
            'name' => () ==> $this->formattedName(),
            'label' => () ==> $this->formattedName().' #'.(string)$this->id,
            'contact' => () ==>
                new ValidatedInput(dict['email' => $this->email]),
            'optional' => () ==> $this->bio,
            'stamp' => () ==> new \DateTime('2026-01-02T03:04:05.123456+05:30'),
            'private' => () ==> {
                $this->privateReads++;
                return 'private';
            },
        ];
    }
}

final class InheritedAccessorUser extends AccessorUser {}

<<Appends('optional', 'private')>>
trait PrivateAccessorAppends {}

final class TraitAccessorUser extends AccessorUser {
    use PrivateAccessorAppends;
}

<<Appends('contact')>>
final class OwnAccessorUser extends AccessorUser {
    use PrivateAccessorAppends;
}

final class BioValue implements Arrayable<string, mixed> {
    public function __construct(public ?string $text) {}

    public function toArray(): dict<string, mixed> {
        return dict['text' => $this->text];
    }
}

final class BioCast implements CastsAttributes<?string, BioValue> {
    public function get(?string $value): BioValue {
        return new BioValue($value);
    }

    public function set(BioValue $value)[]: ?string {
        return $value->text;
    }
}

final class ProfileValue {
    public function __construct(
        public string $name,
        public ?string $bio,
        public int $score,
    ) {}
}

final class ProfileCast
    implements CastsAttributes<((string, ?string), int), ProfileValue> {
    public function get(((string, ?string), int) $value): ProfileValue {
        list(list($name, $bio), $score) = $value;
        return new ProfileValue($name, $bio, $score);
    }

    public function set(ProfileValue $value)[]: ((string, ?string), int) {
        return tuple(tuple($value->name, $value->bio), $value->score);
    }
}

final class ProfileCastUser extends Models\Users {
    private ?ProfileCast $profileCast = null;

    private function profileCaster(): ProfileCast {
        $this->profileCast ??= new ProfileCast();
        return $this->profileCast;
    }

    private function profileColumns(
    ): CastColumns<Models\UsersFields, ((string, ?string), int)> {
        return $this->pairCastColumns(
            $this->pairCastColumns(
                $this->castColumn(#name),
                $this->castColumn(#bio),
            ),
            $this->castColumn(#score),
        );
    }

    public function profile(): ProfileValue {
        return $this->getClassCastableAttributeValues<
            ((string, ?string), int),
            ProfileValue,
        >($this->profileColumns(), $this->profileCaster());
    }

    public function setProfile(ProfileValue $profile): void {
        $this->setClassCastableAttributes(
            $this->profileColumns(),
            $this->profileCaster(),
            $profile,
        );
    }

    public function bindOverlappingBio(): void {
        $this->getClassCastableAttributeValue<?string, BioValue>(
            #bio,
            new BioCast(),
        );
    }

    public function bindDuplicateColumns(): void {
        $name = $this->castColumn(#name);
        $this->pairCastColumns($name, $name);
    }
}

<<Appends('profile')>>
final class CastValueUser extends Models\Users {
    private ?BioCast $bioCast = null;

    private function bioCaster(): BioCast {
        $this->bioCast ??= new BioCast();
        return $this->bioCast;
    }

    public function bioValue(): BioValue {
        return $this->getClassCastableAttributeValue<?string, BioValue>(
            #bio,
            $this->bioCaster(),
        );
    }

    public function setBioValue(BioValue $value): this {
        return
            $this->setClassCastableAttribute(#bio, $this->bioCaster(), $value);
    }

    <<__Override>>
    protected function attributeAccessors(): dict<string, AttributeAccessor> {
        return dict['profile' => Attribute::get(() ==> $this->bioValue())];
    }

    <<__Override>>
    protected function attributeSetters(
    ): vec<AttributeSetter<Models\UsersFields>> {
        return vec[
            $this->attributeSetter<string>(
                #name,
                (string $name) ==> Str\trim($name),
            ),
        ];
    }
}

<<Appends('contact', 'comment', 'live', 'sequence')>>
final class CachedAccessorUser extends Models\Users {
    public dict<string, int> $reads = dict[];

    private function accessed(string $name): int {
        $count = ($this->reads[$name] ?? 0) + 1;
        $this->reads[$name] = $count;
        return $count;
    }

    <<__Override>>
    protected function attributeAccessors(): dict<string, AttributeAccessor> {
        return dict[
            'name' => Attribute::get(() ==> {
                $this->accessed('name');
                return Str\uppercase($this->name);
            })->shouldCache(),
            'contact' => Attribute::make(() ==> {
                $this->accessed('contact');
                return new ValidatedInput(dict['email' => $this->email]);
            }),
            'comment' => Attribute::get(() ==> {
                $this->accessed('comment');
                return $this->bio;
            })->shouldCache(),
            'live' => Attribute::get(
                () ==>
                    new ValidatedInput(dict['read' => $this->accessed('live')]),
            )->withoutObjectCaching(),
            'sequence' => Attribute::get(() ==> $this->accessed('sequence')),
        ];
    }
}

async function model_attribute_accessors(
    Hacklar\Executor $db,
): Awaitable<void> {
    $model = new InheritedAccessorUser($db, shape(
        'id' => 1981,
        'name' => 'Ada',
        'email' => 'accessors@example.test',
    ));
    invariant(
        $model->getAppends() === vec['stamp', 'label', 'contact', 'optional'] &&
            (new TraitAccessorUser($db))->getAppends() ===
                vec['stamp', 'optional', 'private'] &&
            (new OwnAccessorUser($db))->getAppends() ===
                vec['stamp', 'contact'],
        'Class and trait append declarations follow Laravel lookup precedence',
    );

    await $model->save();
    $fields = $model->toArray();
    invariant(
        ($fields['name'] ?? null) === 'ADA' &&
            ($fields['stamp'] ?? null) === '2026-01-01T21:34:05.123456Z' &&
            ($fields['label'] ?? null) === 'ADA #1981' &&
            ($fields['contact'] ?? null) ===
                dict['email' => 'accessors@example.test'] &&
            C\contains_key($fields, 'optional') &&
            $fields['optional'] is null &&
            $model->name === 'Ada' &&
            $model->toRow()['name'] === 'Ada' &&
            $model->isClean(),
        'Accessors serialize visible stored and appended values without changing stored attributes',
    );

    $clone = clone $model;
    $clone->append('private', 'label')
        ->append(vec['private', 'stamp'])
        ->makeHidden(vec['private', 'name'])
        ->setVisible(vec['name', 'label', 'private']);
    invariant(
        $clone->getAppends() ===
            vec['stamp', 'label', 'contact', 'optional', 'private'] &&
            $clone->attributesToArray() === dict['label' => 'ADA #1981'] &&
            $clone->privateReads === 0 &&
            !$model->hasAppended('private'),
        'Append names are deduplicated and hidden attributes never invoke accessors',
    );
    $empty = $clone->setAppends(vec['label', 'label'])->withoutAppends();
    invariant(
        $empty->getAppends() === vec[] &&
            $empty->attributesToArray() === dict[] &&
            $model->hasAppended('label'),
        'Changing a clone append list leaves the source instance unchanged',
    );

    $model->name = 'Grace';
    await $model->save();
    $reloaded = await Models\Users::findOrFail(1981, $db);
    invariant(
        ($model->toArray()['label'] ?? null) === 'GRACE #1981' &&
            $reloaded->name === 'Grace' &&
            !C\contains_key($model->getAttributes(), 'label') &&
            !C\contains_key($model->getRawOriginal(), 'label'),
        'Computed attributes reevaluate after a public property write and remain outside persistence',
    );
    await $model->delete();
}

async function model_accessor_cache(Hacklar\Executor $db): Awaitable<void> {
    $model = new CachedAccessorUser($db, shape(
        'id' => 1982,
        'name' => 'Ada',
        'email' => 'cache@example.test',
    ));
    await $model->save();
    $first = $model->attributesToArray();
    $second = $model->toArray();
    invariant(
        ($first['name'] ?? null) === 'ADA' &&
            ($second['name'] ?? null) === 'ADA' &&
            ($second['contact'] ?? null) ===
                dict['email' => 'cache@example.test'] &&
            C\contains_key($second, 'comment') &&
            $second['comment'] is null &&
            ($first['live'] ?? null) === dict['read' => 1] &&
            ($second['live'] ?? null) === dict['read' => 2] &&
            ($first['sequence'] ?? null) === 1 &&
            ($second['sequence'] ?? null) === 2 &&
            $model->reads ===
                dict[
                    'name' => 1,
                    'contact' => 1,
                    'comment' => 1,
                    'live' => 2,
                    'sequence' => 2,
                ],
        'Export caches objects by default and supports scalar, null, and uncached reads',
    );

    $clone = clone $model;
    $clone->attributesToArray();
    invariant(
        ($clone->reads['contact'] ?? null) === 2 &&
            ($model->reads['contact'] ?? null) === 1,
        'A clone computes its own attribute objects',
    );
    $clone->makeHidden(vec['contact']);
    $clone->email = 'clone@example.test';
    invariant(
        !C\contains_key($clone->attributesToArray(), 'contact') &&
            ($clone->reads['contact'] ?? null) === 2,
        'A hidden accessor is skipped after its cache is invalidated',
    );

    $model->makeHidden(vec['email']);
    $model->email = 'pending@example.test';
    $model->bio = 'Pending bio';
    $dirty = $model->attributesToArray();
    invariant(
        ($dirty['contact'] ?? null) ===
            dict['email' => 'pending@example.test'] &&
            ($dirty['comment'] ?? null) === 'Pending bio' &&
            ($model->reads['contact'] ?? null) === 2 &&
            ($model->reads['comment'] ?? null) === 2,
        'Direct property changes invalidate even accessors that depend on a hidden column',
    );

    await $model->update(shape('name' => 'Grace'));
    $partial = $model->attributesToArray();
    $stored = await Models\Users::findOrFail(1982, $db);
    invariant(
        ($partial['name'] ?? null) === 'GRACE' &&
            ($partial['contact'] ?? null) ===
                dict['email' => 'pending@example.test'] &&
            $model->getAttribute(#name) === 'Grace' &&
            $stored->email === 'cache@example.test' &&
            $stored->bio is null &&
            $model->isDirty('email'),
        'Cached export values follow partial updates and pending model edits',
    );

    await $model->save();
    $model->attributesToArray();
    $reads = $model->reads['contact'] ?? 0;
    await $model->refresh();
    $refreshed = $model->attributesToArray();
    invariant(
        $model->email === 'pending@example.test' &&
            $model->isClean() &&
            ($refreshed['contact'] ?? null) ===
                dict['email' => 'pending@example.test'] &&
            ($model->reads['contact'] ?? null) === $reads + 1 &&
            !C\contains_key($model->getRawOriginal(), 'contact'),
        'Reloading the row clears the accessor cache and preserves stored values',
    );
    await $model->delete();
}

async function model_cast_writeback(Hacklar\Executor $db): Awaitable<void> {
    $user = new CastValueUser($db, shape(
        'id' => 1983,
        'name' => '  Ada  ',
        'email' => 'cast@example.test',
    ));
    $initial = new BioValue(null);
    $assigned = $user->setBioValue($initial);
    $initial->text = 'Initial bio';
    invariant(
        $assigned === $user &&
            $user->bioValue() === $initial &&
            $user->name === 'Ada' &&
            $user->getAttribute(#bio) === 'Initial bio',
        'Typed setters and newly assigned cast objects participate in insert values',
    );
    await $user->save();
    $bio = $user->bioValue();
    invariant(
        $bio !== $initial && $bio->text === 'Initial bio' && $user->isClean(),
        'An insert reloads backing columns and detaches old cast objects',
    );

    $bio->text = 'Pending edit';
    invariant(
        $user->isDirty('bio') &&
            ($user->toArray()['profile'] ?? null) ===
                dict['text' => 'Pending edit'],
        'Object edits reach dirty tracking and computed export before the row is saved',
    );
    $clone = clone $user;
    $copy = $clone->bioValue();
    $copy->text = 'Independent edit';
    invariant(
        $copy !== $bio &&
            $clone->getAttribute(#bio) === 'Independent edit' &&
            $clone->bio === 'Pending edit' &&
            $bio->text === 'Pending edit',
        'Clones capture scalar pending values and decode a separate cast object',
    );

    await $user->update(shape('name' => '  Grace  '));
    $stored = await Models\Users::findOrFail(1983, $db);
    invariant(
        $stored->name === 'Grace' &&
            $stored->bio === 'Initial bio' &&
            $user->bioValue() === $bio &&
            $user->isDirty('bio'),
        'Partial updates normalize their selected fields and keep unselected object edits pending',
    );
    await $user->save();
    $stored = await Models\Users::findOrFail(1983, $db);
    invariant(
        $stored->bio === 'Pending edit' &&
            $user->bio === 'Pending edit' &&
            $user->isClean() &&
            $user->bioValue() !== $bio,
        'Whole-row save writes the cast value and refreshes public properties',
    );

    $old = $user->bioValue();
    $old->text = 'Ignored cached edit';
    $user->bio = 'Direct edit';
    $user->name = '  Direct name  ';
    await $user->save();
    invariant(
        $user->bio === 'Direct edit' &&
            $user->name === '  Direct name  ' &&
            $user->bioValue()->text === 'Direct edit',
        'A changed public column takes precedence over its previously cached object',
    );
    $user->setAttribute(#name, '  Label name  ');
    invariant(
        $user->name === 'Label name',
        'Typed label assignment runs its setter',
    );
    $pending = $user->bioValue();
    $pending->text = 'Discarded edit';
    await $user->refresh();
    invariant(
        $user->bioValue() !== $pending &&
            $user->bio === 'Direct edit' &&
            $user->name === '  Direct name  ' &&
            $user->isClean(),
        'Refresh discards pending typed setter and cast changes',
    );
    await $user->delete();
}

async function model_multi_column_casts(Hacklar\Executor $db): Awaitable<void> {
    $user = new ProfileCastUser($db, shape(
        'id' => 1984,
        'name' => 'Draft',
        'email' => 'profile-cast@example.test',
    ));
    $initial = new ProfileValue('Ada', null, 0);
    $user->setProfile($initial);
    $initial->bio = 'Initial bio';
    await $user->save();
    invariant(
        $user->name === 'Ada' &&
            $user->bio === 'Initial bio' &&
            $user->score === 0,
        'A composed cast supplies all backing columns on insertion',
    );

    $profile = $user->profile();
    $profile->name = 'Object name';
    $profile->bio = 'Pending bio';
    $profile->score = 20;
    $user->name = 'Direct name';
    $current = $user->profile();
    invariant(
        $profile !== $current &&
            $current->name === 'Direct name' &&
            $current->bio === 'Pending bio' &&
            $current->score === 20 &&
            $user->getAttribute(#bio) === 'Pending bio' &&
            $user->isDirty('score'),
        'An edited backing column replaces its value while the other cast edits stay pending',
    );
    $clone = clone $user;
    $clone->profile()->bio = 'Separate bio';
    invariant(
        $clone->bio === 'Pending bio' &&
            $clone->getAttribute(#bio) === 'Separate bio' &&
            $user->getAttribute(#bio) === 'Pending bio',
        'A clone carries scalar snapshots of pending writes for every bound column',
    );

    await $user->update(shape('name' => 'Selected name'));
    $stored = await Models\Users::findOrFail(1984, $db);
    invariant(
        $stored->name === 'Selected name' &&
            $stored->bio === 'Initial bio' &&
            $stored->score === 0 &&
            $user->isDirty('bio') &&
            $user->isDirty('score') &&
            $user->profile()->bio === 'Pending bio' &&
            $user->profile()->score === 20,
        'Updating one backing column keeps pending edits to unselected columns',
    );
    $user->profile()->score = 21;
    $user->bio = 'Direct bio';
    await $user->save();
    invariant(
        $user->name === 'Selected name' &&
            $user->bio === 'Direct bio' &&
            $user->score === 21 &&
            $user->isClean(),
        'Whole saves persist the merged public and cast values',
    );

    $user->profile();
    try {
        $user->bindOverlappingBio();
        invariant_violation('An overlapping cast binding should fail');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() ===
                'Value casts cannot share a backing column',
            'Overlapping casts are rejected before they can compete for write-back',
        );
    }
    try {
        $user->bindDuplicateColumns();
        invariant_violation('A duplicate backing column should fail');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'A value cast cannot bind a column twice',
            'One binding cannot write the same column twice',
        );
    }
    $user->profile()->score = 99;
    await $user->refresh();
    invariant(
        $user->profile()->score === 21 && $user->isClean(),
        'Refresh discards pending grouped cast edits',
    );
    await $user->delete();
}

final class StandardCastUser extends Models\Users {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict[
            'name' => 'decimal:2',
            'bio' => 'immutable_datetime:Y-m-d H:i:s.uP',
            'score' => 'boolean',
        ];
    }
}

async function model_standard_casts(Hacklar\Executor $db): Awaitable<void> {
    $user = new StandardCastUser($db, shape(
        'id' => 1985,
        'name' => '9007199254740993.995',
        'email' => 'standard-cast@example.test',
        'bio' => '2026-04-05T01:02:03.123456+01:00',
        'score' => 1,
    ));
    await $user->save();
    $array = $user->attributesToArray();
    invariant(
        $user->hasCast('name', 'decimal') &&
            $user->hasCast('bio', vec['immutable_custom_datetime']) &&
            !$user->hasCast('email', 'boolean') &&
            ($array['name'] ?? null) === '9007199254740994.00' &&
            ($array['bio'] ?? null) === '2026-04-05 01:02:03.123456+01:00' &&
            ($array['score'] ?? null) === true &&
            $user->name === '9007199254740993.995' &&
            $user->getAttribute(#score) === 1,
        'Model declarations apply built-in export casts and leave typed storage fields available',
    );

    $user->name = '9007199254740994.004';
    $user->bio = '2026-04-05T00:02:03.123456Z';
    invariant(
        $user->isClean('name', 'bio'),
        'Equivalent scaled decimals and instants compare clean',
    );
    await $user->update(shape('score' => 0));
    $stored = await Models\Users::findOrFail(1985, $db);
    invariant(
        ($user->toArray()['score'] ?? null) === false &&
            $stored->name === '9007199254740993.995' &&
            $stored->bio === '2026-04-05T01:02:03.123456+01:00' &&
            $user->name === '9007199254740994.004',
        'Partial updates do not persist other raw property edits',
    );

    $clone = clone $user;
    $clone->name = '-0.004';
    $clone->bio = '2026-04-05T01:02:03.123456+01:00';
    $date = $clone->mergeCasts(dict['bio' => 'date'])->attributesToArray();
    invariant(
        ($date['name'] ?? null) === '0.00' &&
            ($date['bio'] ?? null) === '2026-04-04T23:00:00.000000Z' &&
            $user->hasCast('bio', 'immutable_custom_datetime'),
        'Instance casts are independent and default dates serialize at the start of their day',
    );
    $clone->name = '-9.995e1';
    $clone->bio = '1700000000.125';
    $epoch =
        $clone->mergeCasts(dict['bio' => 'timestamp'])->attributesToArray();
    invariant(
        ($epoch['name'] ?? null) === '-99.95' &&
            ($epoch['bio'] ?? null) === 1700000000,
        'Scientific notation scales as decimal and numeric dates can export Unix seconds',
    );
    $clone->name = '-Infinity';
    $float = $clone->mergeCasts(dict['name' => 'double'])->attributesToArray();
    invariant(
        ($float['name'] ?? null) === -\INF,
        'Floating casts preserve negative infinity',
    );

    $source = '{"visible":true,"items":[1,null]}';
    $post = await Models\Posts::create(
        shape(
            'id' => 1985,
            'user_id' => 1985,
            'title' => 'Schema JSON cast',
            'metadata' => $source,
        ),
        $db,
    );
    invariant(
        $post->hasCast('metadata', 'array') &&
            ($post->toArray()['metadata'] ?? null) ===
                dict['visible' => true, 'items' => vec[1, null]] &&
            $post->toRow()['metadata'] === $source,
        'The generated JSON cast decodes nested containers on ordinary model export',
    );
    $object = $post->mergeCasts(dict['metadata' => 'object'])->toArray();
    invariant(
        ($object['metadata'] ?? null) is \stdClass,
        'An explicit object cast preserves the JSON object representation',
    );
    $post->metadata = null;
    $missing = $post->toArray();
    invariant(
        C\contains_key($missing, 'metadata') && $missing['metadata'] is null,
        'Null values survive primitive casts',
    );
    await $post->delete();
    await $user->delete();
}

function model_attribute_visibility(\Hacklar\Executor $db): void {
    $user = new VisibleUser($db);
    $user->setRawAttributes(
        dict[
            'id' => '12',
            'name' => 'Ada',
            'email' => 'ada@example.test',
            'bio' => null,
            'score' => 4,
        ],
        true,
    );
    $user->name = 'Updated';
    invariant(
        $user->attributesToArray() === dict['id' => 12, 'name' => 'Updated'],
        'Visible attributes use typed casts, current properties and hidden precedence',
    );

    $draft = clone $user;
    $draft->makeVisibleIf($model ==> $model->id === 12, 'email')
        ->makeVisible('bio')
        ->makeHiddenIf(false, 'name')
        ->makeHidden('id', 'id');
    invariant(
        $draft->attributesToArray() ===
            dict[
                'name' => 'Updated',
                'email' => 'ada@example.test',
                'bio' => null,
            ] &&
            $draft->getHidden() === vec['id'] &&
            $user->getHidden() === vec['email'] &&
            $user->getVisible() === vec['id', 'name', 'email'] &&
            ($user->getAttributes()['email'] ?? null) === 'ada@example.test',
        'Visibility changes are independent across clones and preserve nullable and stored attributes',
    );

    $secret = new Models\Secrets($db);
    $secret->setRawAttributes(
        dict['secret_key' => 'fixture', 'contents' => 'opaque bytes'],
    );
    $secret->setVisible(vec[])->setHidden(vec['contents']);
    invariant(
        $secret->attributesToArray() === dict['secret_key' => 'fixture'] &&
            $secret->toArray() === dict['secret_key' => 'fixture'] &&
            ($secret->getAttributes()['contents'] ?? null) === 'opaque bytes',
        'Hidden encrypted values are filtered before decryption',
    );
}

function edit_model_clone(SnapshotUser $model): SnapshotUser {
    $draft = clone $model;
    $draft->note = 'draft';
    $draft->tags[] = 'draft';
    $draft->exists = false;
    return $draft;
}

function inspect_model_state(
    readonly Models\Users $model,
)[]: dict<string, \HackCompat\Scalar> {
    return $model->getRawOriginal();
}

function model_has_name(
    readonly Models\Users $model,
    string $expected,
)[]: bool {
    return $model->name === $expected;
}

function discard_model_edits(Models\Users $model)[write_props]: void {
    $model->discardChanges();
}

<<__EntryPoint>>
async function model_instance_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        model_attribute_visibility($db);
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
        ));
        await model_attribute_accessors($db);
        await model_accessor_cache($db);
        await model_cast_writeback($db);
        await model_multi_column_casts($db);
        await model_standard_casts($db);
        $post = await Models\Posts::create(
            shape(
                'id' => 1,
                'user_id' => 1,
                'title' => 'Typed post',
            ),
            $db,
        );
        $note = await Models\Notes::create(
            shape(
                'id' => 1,
                'body' => 'Typed note',
            ),
            $db,
        );
        invariant(
            $post->getAttribute(#title) === 'Typed post' &&
                $note->getAttribute(#body) === 'Typed note' &&
                ($post->getCasts()['rating'] ?? '') === 'float',
            'Generated instance factories work across model schemas',
        );
        $post->user_id = 2;
        $post->title = 'Revised post';
        invariant(
            await $post->save() &&
                $post->getAttribute(#user_id) === 1 &&
                $post->title === 'Revised post',
            'Whole-model saves write exposed mutable fields and restore schema-skipped columns',
        );
        $post->setAttribute(#rating, 0.1);
        await $post->save();
        $post->setAttribute(#rating, 0.1 + 1.0e-16);
        invariant(
            $post->isClean('rating'),
            'Float casts use PHP epsilon comparison',
        );
        $post->setAttribute(#rating, 0.2);
        invariant(
            $post->isDirty('rating'),
            'Larger float changes remain dirty',
        );
        $user = new ObservedUser($db, shape(
            'id' => 1,
            'name' => 'Original',
            'email' => 'model@example.test',
        ));
        $alias = $user;
        $beforeInsert = clone $user;
        $snapshotUser = new SnapshotUser($db);
        $draftUser = edit_model_clone($snapshotUser);
        invariant(
            $snapshotUser->note === 'original' &&
                $snapshotUser->tags === vec['original'] &&
                $draftUser->note === 'draft' &&
                $draftUser->tags === vec['original', 'draft'],
            'Ordinary mutable model properties and their value arrays copy on clone',
        );
        $existed = $user->exists;
        $connection = $user->getConnection();
        invariant(
            !$existed &&
                $connection->dialect() === $db->dialect() &&
                $user->isDirty(vec[]) &&
                $user->getAttribute(#name) === 'Original',
            'New models hold typed attributes before persistence',
        );
        invariant(
            await $user->save() &&
                \spl_object_hash($alias) === \spl_object_hash($user) &&
                $alias->exists &&
                !$beforeInsert->exists &&
                $user->exists &&
                $user->wasRecentlyCreated &&
                $user->isClean(vec['name', 'email']) &&
                $user->getAttribute(#score) === 0 &&
                $user->getAttribute(#bio) is null &&
                $user->events === vec['saving', 'creating', 'created', 'saved'],
            'Instance save inserts, hydrates defaults and runs the creation lifecycle',
        );
        $user->events = vec[];
        $beforeUpdate = clone $user;
        $draft = clone $user;
        $draft->name = 'Changed';
        invariant(
            $alias->getAttribute(#name) === 'Original' &&
                $beforeUpdate->getAttribute(#name) === 'Original' &&
                $draft->getAttribute(#name) === 'Changed',
            'Editing a draft leaves the authoritative model and snapshots unchanged',
        );
        $filled = $user->fill(shape(
            'name' => $draft->getAttribute(#name),
            'bio' => null,
        ));
        invariant(
            \spl_object_hash($filled) === \spl_object_hash($user) &&
                $alias->getAttribute(#name) === 'Changed' &&
                $user->isDirty(vec['name']) &&
                $user->isDirty('email', 'name') &&
                !$user->isDirty(vec['bio', 'score']) &&
                $user->getDirty() === dict['name' => 'Changed'],
            'Typed setters track changed values and ignore equivalent values',
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE users SET score = 17 WHERE id = 1'),
        );
        invariant(
            await $user->save() &&
                $alias->getAttribute(#name) === 'Changed' &&
                $alias->getChanges() === dict['name' => 'Changed'] &&
                $beforeUpdate->getAttribute(#name) === 'Original' &&
                $beforeUpdate->getChanges() === dict[] &&
                $user->isClean() &&
                $user->wasChanged(vec['name']) &&
                !$user->wasChanged(vec['score']) &&
                $user->getChanges() === dict['name' => 'Changed'] &&
                $user->getPrevious() === dict['name' => 'Original'] &&
                $user->wasChanged(vec[]) &&
                $user->events === vec['saving', 'updating', 'updated', 'saved'],
            'Whole-model save refreshes the original snapshot and records the changed name',
        );
        $snapshot = inspect_model_state(readonly $user);
        $snapshot['name'] = 'Copy only';
        invariant(
            $snapshot['name'] === 'Copy only' &&
                model_has_name(readonly $user, 'Changed') &&
                ($user->getRawOriginal()['name'] ?? null) === 'Changed',
            'Readonly inspection returns a value snapshot without exposing model mutation',
        );
        $loaded = (await Models\Users::find(1, $db)) as nonnull;
        invariant(
            $loaded->getAttribute(#score) === 0 &&
                $loaded->getAttribute(#name) === 'Changed' &&
                !$loaded->wasRecentlyCreated &&
                $loaded->isClean(),
            'Whole-model save restores stored writable fields to the model values',
        );
        $retrieved = await $user->newQuery()->where(#id, 1)->first();
        invariant(
            $retrieved is ObservedUser &&
                $retrieved->events === vec['retrieved'] &&
                $user->events === vec['saving', 'updating', 'updated', 'saved'],
            'Query hydration retrieves a fresh subclass instance and fires its event',
        );
        $subclass = await ObservedUser::find(1, $db);
        invariant(
            $subclass is ObservedUser && $subclass->events === vec['retrieved'],
            'Static queries hydrate the model subclass through late binding',
        );
        $user->setAttribute(#name, 'Unsaved');
        $fresh = (await $user->fresh()) as nonnull;
        invariant(
            \spl_object_hash($fresh) !== \spl_object_hash($user) &&
                $fresh->getAttribute(#name) === 'Changed' &&
                $user->getAttribute(#name) === 'Unsaved' &&
                $user->isDirty(),
            'fresh returns another model without changing the current instance',
        );
        $refreshed = await $user->refresh();
        invariant(
            $refreshed->getAttribute(#name) === 'Changed' &&
                \spl_object_hash($refreshed) === \spl_object_hash($user) &&
                $alias->getAttribute(#name) === 'Changed' &&
                $user->getAttribute(#score) === 0 &&
                $user->isClean(),
            'refresh replaces current attributes and synchronizes the original values',
        );
        $user->events = vec[];
        invariant(
            await $user->save() &&
                $user->events === vec['saving', 'updating', 'updated', 'saved'],
            'A clean attached model still runs the whole-write lifecycle',
        );
        $user->events = vec[];
        $user->restoreNameOnUpdate = true;
        $user->setAttribute(#name, 'Restored by the updating hook');
        invariant(
            await $user->save() &&
                $user->isClean() &&
                $user->getAttribute(#name) === 'Changed' &&
                $user->events === vec['saving', 'updating', 'updated', 'saved'],
            'Whole-model save runs even when an updating hook restores the original name',
        );
        $user->restoreNameOnUpdate = false;
        invariant(
            await $user->update(shape('name' => 'Updated')) &&
                $alias->getAttribute(#name) === 'Updated' &&
                $beforeUpdate->getAttribute(#name) === 'Original',
            'Instance update fills typed attributes and saves',
        );
        $user->id = 2;
        invariant(
            await $user->save(),
            'An attempted identity change still saves the original row',
        );
        $oldKey = await Models\Users::find(1, $db);
        $newKey = await Models\Users::find(2, $db);
        invariant(
            $oldKey is nonnull && $newKey is null && $user->id === 1,
            'Save uses and reloads the original identity without writing it',
        );
        $user->events = vec[];
        $user->veto = 'updating';
        $user->setAttribute(#name, 'Vetoed');
        $saved = await $user->save();
        $persisted = (await Models\Users::find(1, $db)) as nonnull;
        invariant(
            !$saved &&
                $user->isDirty() &&
                $user->events === vec['saving', 'updating'] &&
                $persisted->getAttribute(#name) === 'Updated',
            'A veto leaves pending attributes dirty and does not write',
        );
        $user->veto = null;
        discard_model_edits($user);
        invariant(
            $user->getAttribute(#name) === 'Updated' &&
                $user->isClean() &&
                $user->getChanges() === dict[] &&
                $user->getPrevious() === dict[],
            'discardChanges restores originals and clears saved change history',
        );
        await $user->refresh();
        $other = await Models\Users::create(
            shape(
                'id' => 3,
                'name' => 'Factory',
                'email' => 'factory@example.test',
            ),
            $db,
        );
        invariant(
            $other->exists && $other->getAttribute(#name) === 'Factory',
            'create returns a persistent model instance',
        );
        $otherAlias = $other;
        $otherSnapshot = clone $other;
        $otherDraft = clone $other;
        $otherDraft->setAttribute(#name, 'Saved clone');
        invariant(
            await $otherDraft->save() &&
                $otherDraft->getAttribute(#name) === 'Saved clone' &&
                $otherAlias->getAttribute(#name) === 'Factory' &&
                $otherSnapshot->getAttribute(#name) === 'Factory',
            'Saving a clone persists its values without replacing the original object',
        );
        await $other->refresh();
        invariant(
            $otherAlias->getAttribute(#name) === 'Saved clone' &&
                $otherSnapshot->getAttribute(#name) === 'Factory',
            'Refreshing the shared instance updates its aliases and preserves snapshots',
        );
        $models = await Models\Users::query($db)->orderBy(#id)->getModels();
        invariant(
            C\count($models) === 2 && $models[0]->getAttribute(#id) === 1,
            'getModels hydrates independent attached instances',
        );
        $read = await Models\Users::query($db)->orderBy(#id)->get();
        invariant(
            C\count($read) === 2 &&
                \spl_object_hash($read[0]) !== \spl_object_hash($models[0]) &&
                $read[0]->toRow() === $models[0]->toRow() &&
                \spl_object_hash($read[0]->getConnection()) ===
                    \spl_object_hash($db) &&
                $read[0]->exists &&
                !$read[0]->wasRecentlyCreated &&
                $read[0]->isClean(),
            'get returns independent clean models attached to the query executor',
        );
        await $db->transaction(async $tx ==> {
            $first = await Models\Users::query($tx)->where(#id, 3)->first();
            invariant(
                $first is nonnull &&
                    \spl_object_hash($first->getConnection()) ===
                        \spl_object_hash($tx),
                'first attaches the result to the transaction',
            );
            $before = $first->toRow();
            invariant(
                await $first->update(shape('score' => 42)) &&
                    $first->getAttribute(#score) === 42 &&
                    $before['score'] === 0,
                'Models returned by first can be saved and their row projections are snapshots',
            );
            $missing = await Models\Users::query($tx)->where(#id, 4)->first();
            invariant(
                $missing is null,
                'first returns null when no model matches',
            );
        });
        $persistedScore =
            await Models\Users::query($db)->where(#id, 3)->pluck(#score);
        invariant(
            $persistedScore === vec[42],
            'Persisted an attached query result',
        );
        $unsaved = new Models\Users($db, shape(
            'id' => 4,
            'name' => 'Pending',
            'email' => 'pending@example.test',
        ));
        $updated = await $unsaved->update(shape('name' => 'Ignored'));
        $deleted = await $unsaved->delete();
        invariant(
            !$updated &&
                $unsaved->getAttribute(#name) === 'Pending' &&
                $deleted is null,
            'Updating or deleting an unsaved model does not write',
        );
        $user->events = vec[];
        $deleted = await $user->delete();
        $missing = await Models\Users::find(1, $db);
        invariant(
            $deleted === true &&
                !$user->exists &&
                !$alias->exists &&
                $beforeUpdate->exists &&
                $user->events === vec['deleting', 'deleted'] &&
                $missing is null,
            'Instance delete runs its lifecycle and marks the model as absent',
        );
        if ($db->dialect() === Hacklar\Dialect::SQLITE) {
            $replica =
                await \Illuminate\Database\Connectors\SQLiteConnector::open(
                    ':memory:',
                );
            try {
                await $replica->execute(Hacklar\Sql::raw(
                    'CREATE TABLE users (id BIGINT PRIMARY KEY, name TEXT, email TEXT, bio TEXT, score INTEGER)',
                ));
                $connections =
                    new Hacklar\ReadWriteConnection($db, $replica, false);
                $written = await Models\Users::create(
                    shape(
                        'id' => 5,
                        'name' => 'Primary',
                        'email' => 'primary@example.test',
                    ),
                    $connections,
                );
                $lagging = await Models\Users::find(5, $connections);
                $current = await $written->fresh();
                invariant(
                    $written->getAttribute(#score) === 0 &&
                        $lagging is null &&
                        $current is nonnull &&
                        $current->getAttribute(#name) === 'Primary',
                    'Insert hydration and fresh use the primary even when replica reads are not sticky',
                );
            } finally {
                await $replica->close();
            }
        }
        \printf(
            "Attached model instances passed with %s\n",
            (string)$db->dialect(),
        );
    } finally {
        await $db->close();
    }
}
