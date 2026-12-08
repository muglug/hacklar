namespace Hacklar;

// A null identity represents a guest. A policy returns null to allow the
// action or an HttpError to preserve the denial's public status and message.
final class Ability<TUser, TResource> {
    public function __construct(
        private (function(
            ?TUser,
            TResource,
        ): Awaitable<?\Hacklar\HttpError>) $policy,
        private ?(function(?TUser, TResource): Awaitable<?bool>) $before = null,
    ) {}

    private async function denial(
        ?TUser $user,
        TResource $resource,
    ): Awaitable<?\Hacklar\HttpError> {
        $before = $this->before;
        if ($before is nonnull) {
            $override = await $before($user, $resource);
            if ($override is nonnull)
                return
                    $override ? null : new \Hacklar\HttpError(403, 'Forbidden');
        }
        $check = $this->policy;
        return await $check($user, $resource);
    }

    public async function allows(
        ?TUser $user,
        TResource $resource,
    ): Awaitable<bool> {
        return (await $this->denial($user, $resource)) is null;
    }

    public async function authorize(
        ?TUser $user,
        TResource $resource,
    ): Awaitable<void> {
        $denial = await $this->denial($user, $resource);
        if ($denial is nonnull) throw $denial;
    }
}
