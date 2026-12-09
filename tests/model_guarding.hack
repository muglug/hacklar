namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Database\Eloquent\MassAssignmentException;

final class GuardedUser extends Models\Users {
    <<__Override>>
    protected function defaultFillable(): vec<string> {
        return vec['id', 'name', 'email'];
    }
}

final class GuardCallbackFailed extends \RuntimeException {}

<<__EntryPoint>>
async function model_guarding_tests(): Awaitable<void> {
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $user = await GuardedUser::create(
            shape(
                'id' => 1,
                'name' => 'Original',
                'email' => 'user@example.org',
                'score' => 100,
            ),
            $db,
        );
        invariant(
            $user->getAttribute(#score) === 0,
            'Create applies the allowlist',
        );
        $updated =
            await $user->update(shape('score' => 90, 'name' => 'Updated'));
        invariant(
            $updated &&
                $user->getAttribute(#score) === 0 &&
                $user->getAttribute(#name) === 'Updated',
            'Update persists only allowed attributes on the same instance',
        );
        $forced = $user->forceFill(shape('score' => 12));
        invariant(
            /* HAKANA_IGNORE[StrictObjectEquality] This contract checks model identity. */
            $forced === $user &&
                $user->getAttribute(#score) === 12 &&
                !$user->isFillable('score'),
            'Force fill writes rejected attributes in place and restores guarding',
        );
        $user->setAttribute(#score, 30);
        invariant(
            $user->getAttribute(#score) === 30,
            'Typed direct assignment is explicit',
        );

        $guarded = $user->fillable(vec[])
            ->guard(vec['Sc-or_E'])
            ->mergeGuarded(vec['bio', 'bio'])
            ->getGuarded();
        invariant(
            $user->isGuarded('score') &&
                $user->isGuarded('unknown') &&
                !$user->isGuarded('name') &&
                $guarded === vec['Sc-or_E', 'bio'],
            'Guards normalize aliases and restrict assignment to schema columns',
        );
        $fillable = $user->mergeFillable(vec['score', 'score'])->getFillable();
        invariant(
            $fillable === vec['score'] && $user->isFillable('score'),
            'The allowlist takes precedence over the denylist',
        );

        model_discarded_attribute_contract($user);
        await model_guarding_scope($user);
        echo
            "Eloquent mass assignment, strict discards, and async guard scopes passed\n";
    } finally {
        await $db->close();
    }
}

function model_discarded_attribute_contract(Models\Users $user): void {
    $user->fillable(vec[])->guard(vec['*']);
    invariant(
        $user->totallyGuarded(),
        'A wildcard and empty allowlist guard all keys',
    );
    try {
        $user->fill(shape('score' => 40));
        invariant_violation('A totally guarded model must reject assignment');
    } catch (MassAssignmentException $exception) {
        invariant(
            Str\contains($exception->getMessage(), '[score]'),
            'Rejection identifies the column',
        );
    }

    $user->fillable(vec['name']);
    Models\Users::preventSilentlyDiscardingAttributes();
    try {
        try {
            $user->fill(shape('score' => 40, 'name' => 'Applied'));
            invariant_violation('Strict fill must report a discarded key');
        } catch (MassAssignmentException $exception) {
            invariant(
                Str\contains($exception->getMessage(), '[score]') &&
                    $user->getAttribute(#name) === 'Applied' &&
                    $user->getAttribute(#score) === 30,
                'Strict fill applies allowed values then reports filtered keys',
            );
        }

        $reported = new Ref<vec<vec<string>>>(vec[]);
        Models\Users::handleDiscardedAttributeViolationUsing((
            $model,
            $keys,
            $error,
        ) ==> {
            invariant(
                $model === $user && Str\contains($error->getMessage(), '['),
                'The callback receives the model and exception',
            );
            $reported->value[] = $keys;
        });
        $user->fill(shape('score' => 41, 'bio' => null));
        $user->fillable(vec[])->guard(vec['score']);
        $user->fill(shape('score' => 42, 'name' => 'Reported'));
        invariant(
            $reported->value === vec[vec['score', 'bio'], vec['score']] &&
                $user->getAttribute(#name) === 'Reported',
            'Strict callbacks receive allowlist discards together and explicit guards individually',
        );
    } finally {
        Models\Users::preventSilentlyDiscardingAttributes(false);
        Models\Users::handleDiscardedAttributeViolationUsing(null);
    }
}

async function model_guarding_scope(Models\Users $user): Awaitable<void> {
    Models\Users::unguard();
    try {
        invariant(
            $user->isFillable('score'),
            'Explicit unguard enables assignment',
        );
    } finally {
        Models\Users::reguard();
    }
    $work = Models\Users::unguarded(async () ==> {
        await \HH\Asio\later();
        $user->fill(shape('score' => 82));
        $nested = Models\Users::unguarded(() ==> Models\Users::isUnguarded());
        invariant(
            $nested && $user->getAttribute(#score) === 82,
            'Scope survives a suspension and nested callback',
        );
        throw new GuardCallbackFailed();
    });
    invariant(!$user->isFillable('score'), 'Concurrent callers stay guarded');
    try {
        await $work;
        invariant_violation('Expected the scoped callback to throw');
    } catch (GuardCallbackFailed $_) {
        invariant(
            !$user->isFillable('score'),
            'A failed callback restores guarding',
        );
    }
}
