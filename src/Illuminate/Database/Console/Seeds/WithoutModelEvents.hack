namespace Illuminate\Database\Console\Seeds;

/**
 * Mutes model events while the seeder runs. Laravel's seeder checks for the
 * trait by reflection; here the trait also answers the seeder's check.
 */
trait WithoutModelEvents {
    require extends \Illuminate\Database\Seeder;

    // Wraps $callback so it runs with model events muted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutModelEvents<T>(
        (function(): T) $callback,
    ): (function(): T) {
        return () ==>
            \Illuminate\Database\Eloquent\Model::withoutEvents($callback);
    }

    <<__Override>>
    protected function withoutModelEventsWhileSeeding(): bool {
        return true;
    }
}
