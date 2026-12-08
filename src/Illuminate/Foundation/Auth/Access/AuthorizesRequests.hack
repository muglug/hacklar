namespace Illuminate\Foundation\Auth\Access;

use namespace HH\Lib\Str;
use type Illuminate\Auth\Access\Response;
use type Illuminate\Support\Facades\Gate;

/**
 * Laravel's AuthorizesRequests trait for controllers. Abilities are
 * strings (Laravel also takes backed enums); a class name passed as the
 * ability is the argument, and the ability is guessed from the calling
 * method through debug_backtrace(), as in Laravel. Users are the gate's
 * identity strings. authorizeResource() is left out: it registers
 * controller middleware, and controllers here declare theirs through
 * HasMiddleware.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait AuthorizesRequests {
    // Authorize a given action for the current user.
    public function authorize(
        string $ability,
        mixed $arguments = vec[],
    ): Response {
        list($ability, $arguments) =
            $this->parseAbilityAndArguments($ability, $arguments);

        return Gate::authorize($ability, $arguments);
    }

    // Authorize a given action for a user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function authorizeForUser(
        ?string $user,
        string $ability,
        mixed $arguments = vec[],
    ): Response {
        list($ability, $arguments) =
            $this->parseAbilityAndArguments($ability, $arguments);

        return Gate::forUser($user)->authorize($ability, $arguments);
    }

    // Guesses the ability's name if it wasn't provided.
    protected function parseAbilityAndArguments(
        string $ability,
        mixed $arguments,
    ): (string, mixed) {
        if (!Str\contains($ability, '\\')) return tuple($ability, $arguments);

        $trace = \debug_backtrace(\DEBUG_BACKTRACE_IGNORE_ARGS, 3);
        $frame = $trace[2] ?? null;
        $method = $frame is KeyedContainer<_, _>
            /* HAKANA_IGNORE[RedundantNonnullEntryCheck] hh types backtrace frames as untyped dicts. */
            ? (string)($frame['function'] ?? '')
            : '';

        return tuple($this->normalizeGuessedAbilityName($method), $ability);
    }

    // Normalize the ability name that has been guessed from the method name.
    protected function normalizeGuessedAbilityName(string $ability): string {
        $map = $this->resourceAbilityMap();

        return $map[$ability] ?? $ability;
    }

    // Get the map of resource methods to ability names.
    protected function resourceAbilityMap(): dict<string, string> {
        return dict[
            'index' => 'viewAny',
            'show' => 'view',
            'create' => 'create',
            'store' => 'create',
            'edit' => 'update',
            'update' => 'update',
            'destroy' => 'delete',
        ];
    }

    // Get the list of resource methods which do not have model parameters.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function resourceMethodsWithoutModels(): vec<string> {
        return vec['index', 'create', 'store'];
    }
}
