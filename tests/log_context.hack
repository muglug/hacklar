namespace Hacklar\Test;

use type Illuminate\Log\Context\Repository;

<<__EntryPoint>>
function log_context_test(): void {
    $context = new Repository();
    invariant($context->isEmpty(), 'A new context is empty');
    $context->add('tenant', 'north')
        ->addHidden('token', 'secret')
        ->addIf('tenant', 'south')
        ->addIf('region', 'eu')
        ->addHiddenIf('token', 'other')
        ->addHiddenIf('trace', 'abc');
    invariant(
        $context->all() === dict['tenant' => 'north', 'region' => 'eu'] &&
            $context->allHidden() ===
                dict['token' => 'secret', 'trace' => 'abc'] &&
            $context->has('tenant') &&
            $context->missing('token') &&
            $context->hasHidden('token') &&
            $context->missingHidden('tenant') &&
            $context->getHidden('trace') === 'abc' &&
            $context->only(vec['region']) === dict['region' => 'eu'] &&
            $context->except(vec['region']) === dict['tenant' => 'north'] &&
            $context->onlyHidden(vec['token']) === dict['token' => 'secret'] &&
            $context->exceptHidden(vec['token']) === dict['trace' => 'abc'],
        'Visible and hidden context are kept apart',
    );
    $context->increment('attempts')
        ->increment('attempts', 3)
        ->decrement('attempts');
    $context->decrement('balance', 2)->decrement('balance', 0);
    invariant(
        $context->get('attempts') === 3 && $context->get('balance') === -2,
        'Counters increment and decrement',
    );
    $calls = new \HH\Lib\Ref(0);
    $first = $context->remember('computed', () ==> {
        $calls->value++;
        return 'value';
    });
    $second = $context->remember('computed', () ==> 'other');
    $hidden = $context->rememberHidden('secret', () ==> 'kept');
    $hiddenAgain = $context->rememberHidden('secret', () ==> 'other');
    invariant(
        $first === 'value' &&
            $second === 'value' &&
            $calls->value === 1 &&
            $hidden === 'kept' &&
            $hiddenAgain === 'kept',
        'Remember computes a missing value once',
    );
    $inside = $context->scope(
        () ==> tuple($context->get('tenant'), $context->getHidden('token')),
        dict['tenant' => 'scoped'],
        dict['token' => 'scoped-secret'],
    );
    invariant(
        $inside === tuple('scoped', 'scoped-secret') &&
            $context->get('tenant') === 'north' &&
            $context->getHidden('token') === 'secret',
        'Scoped context is restored',
    );
    $plain = $context->scope(() ==> $context->get('region'));
    invariant($plain === 'eu', 'Scope without data keeps the context');
    invariant(
        $context->pull('region') === 'eu' &&
            $context->missing('region') &&
            $context->pullHidden('trace') === 'abc' &&
            $context->missingHidden('trace'),
        'Pull reads and removes a value',
    );
    invariant(
        $context->forgetHidden('token')->missingHidden('token'),
        'forgetHidden',
    );
    invariant($context->flush()->isEmpty(), 'Flush clears both bags');
    echo "Log context passed\n";
}
