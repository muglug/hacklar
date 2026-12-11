namespace Hacklar;

use type Illuminate\Contracts\Auth\Guard;
use type Illuminate\Http\Request;

type CallbackGuardIdentity = shape('principal' => string, 'user' => nonnull);

// Typed callback guards share a resolver across requests and cache users on
// the specific request. The existing principal-only middleware stays usable.
final class RequestUserGuard<
    <<__Enforceable>> reify TUser as \Illuminate\Contracts\Auth\Authenticatable,
> implements Guard<TUser> {
    private string $key;

    public function __construct(
        private (function(Request): Awaitable<?TUser>) $findUser,
        private (function(TUser): string) $principal,
        // Validates credentials, as Laravel's token guard does; without
        // it validate() is false.
        private ?(function(dict<string, string>): Awaitable<bool>) $validator =
            null,
    ) {
        $this->key = 'auth.request.'.\Illuminate\Support\Str::uuid();
    }

    private function state(Request $request): Awaitable<RequestGuardState> {
        return $request->context->once<RequestGuardState>(
            $this->key,
            async () ==> new RequestGuardState(),
        );
    }

    private async function findIdentity(
        Request $request,
    ): Awaitable<?CallbackGuardIdentity> {
        $user = await ($this->findUser)($request);
        if ($user is null) return null;
        $id = ($this->principal)($user);
        return $id === '' ? null : shape('principal' => $id, 'user' => $user);
    }

    private async function identity(
        Request $request,
    ): Awaitable<?CallbackGuardIdentity> {
        $state = await $this->state($request);
        $identity = $state->override;
        if ($identity is null) {
            $result = await $request->context->once<?CallbackGuardIdentity>(
                $this->key.':identity',
                () ==> $this->findIdentity($request),
            );
            $identity = $state->override ?? $result;
        }
        if ($identity is nonnull)
            $request->setRequestUser($identity['principal'], $identity['user']);
        return $identity;
    }

    public async function user(Request $request): Awaitable<?TUser> {
        $user = (await $this->identity($request))['user'] ?? null;
        return $user is TUser ? $user : null;
    }

    public async function id(Request $request): Awaitable<?string> {
        return (await $this->identity($request))['principal'] ?? null;
    }

    public async function check(Request $request): Awaitable<bool> {
        return (await $this->identity($request)) is nonnull;
    }

    public function hasUser(Request $request): bool {
        return $request->principal is nonnull;
    }

    public async function guest(Request $request): Awaitable<bool> {
        return !await $this->check($request);
    }

    // This guard authenticates a request's credentials through its callback.
    public async function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool> {
        $validator = $this->validator;
        if ($validator is null) return false;
        return await $validator($credentials);
    }

    public async function validateRequest(Request $request): Awaitable<bool> {
        return (await $this->findIdentity($request)) is nonnull;
    }

    // Laravel's guards take any Authenticatable; this one keeps users of
    // its own class.
    public async function setUser(
        Request $request,
        \Illuminate\Contracts\Auth\Authenticatable $user,
    ): Awaitable<this> {
        $user = $user as TUser;
        $id = ($this->principal)($user);
        invariant($id !== '', 'An authenticated principal cannot be empty');
        $state = await $this->state($request);
        $state->override = shape('principal' => $id, 'user' => $user);
        $request->setRequestUser($id, $user);
        return $this;
    }
}
