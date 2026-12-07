namespace Hacklar\Test;

<<__EntryPoint>>
function conditionable_test(): void {
    $fluent = new \Illuminate\Support\Fluent(dict[]);
    $fluent
        ->when('yes', ($f, $v) ==> $f->set('when', $v))
        ->when(
            0,
            ($f, $_) ==> $f->set('skipped', true),
            ($f, $v) ==> $f->set('default', $v),
        )
        ->unless(vec[], ($f, $_) ==> $f->set('unless', true))
        ->unless('0', ($f, $_) ==> $f->set('falsy', true))
        ->unless(
            1,
            ($f, $_) ==> $f->set('never', true),
            ($f, $v) ==> $f->set('otherwise', $v),
        );
    invariant(
        $fluent->get('when') === 'yes' &&
            $fluent->get('skipped') is null &&
            $fluent->get('default') === 0 &&
            $fluent->get('unless') === true &&
            $fluent->get('falsy') === true &&
            $fluent->get('never') is null &&
            $fluent->get('otherwise') === 1,
        'when and unless follow PHP truthiness',
    );
}
